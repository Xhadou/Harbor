// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";

type Sessions = typeof import("../src/lib/profile-sync/sessions.ts");

const source = ts.transpileModule(
  readFileSync(new URL("../src/lib/profile-sync/sessions.ts", import.meta.url), "utf8"),
  { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
).outputText;

/** A fake sync server holding the account's `devices` doc. */
function server() {
  let doc: unknown = null;
  return {
    get: () => doc,
    put: (merge: (a: unknown, b: unknown) => unknown, value: unknown) => {
      doc = doc ? merge(doc, value) : value;
    },
  };
}

function device(srv: ReturnType<typeof server>, secrets = new Map<string, string>()) {
  const data = new Map<string, string>();
  const storage = {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, v),
    removeItem: (k: string) => void data.delete(k),
  };
  let signedIn = true;
  let keyForgotten = false;
  const module = { exports: {} };
  const mocks: Record<string, unknown> = {
    "@tauri-apps/plugin-os": { version: () => "27.0.1" },
    "@/lib/build-info": { APP_VERSION: "1.0.9" },
    "@/lib/platform": { osClass: () => "macos", isAndroidTv: () => false },
    "@/lib/secret-store": {
      getSecret: (k: string) => secrets.get(k) ?? null,
      setSecret: (k: string, v: string | null) =>
        void (v == null ? secrets.delete(k) : secrets.set(k, v)),
    },
    "@/lib/storage-recovery": {
      setItemWithRecovery: (k: string, v: string) => storage.setItem(k, v),
    },
    "@/lib/theme-auth": {
      currentAuthor: () => (signedIn ? { id: "acct" } : null),
      logoutAuthor: async () => {
        signedIn = false;
      },
    },
    "./keys": {
      readJson: (k: string, fallback: unknown) => {
        const raw = storage.getItem(k);
        return raw ? JSON.parse(raw) : fallback;
      },
    },
    "./vault-crypto": { forgetVaultKey: () => (keyForgotten = true) },
    "@/lib/config/endpoints": {
      HARBOR_API_BASE: "https://example.invalid",
      HARBOR_VAULT_SYNC_BASE: "https://vault.example.invalid",
    },
    "./scheduler": { flushSyncNow: () => {}, markSectionDirty: () => {} },
    "./revs": { revOf: () => 0 },
    "./sections": { docKey: (s: string) => `account:${s}` },
    "./types": { ACCOUNT_SCOPE: "account" },
  };
  new Function("require", "module", "exports", "localStorage", source)(
    (name: string) => {
      assert.ok(name in mocks, `Unexpected dependency: ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
    storage,
  );
  const s = module.exports as Sessions;
  const settle = async () => {
    for (let i = 0; i < 10; i++) await Promise.resolve();
  };
  return {
    s,
    storage,
    signedIn: () => signedIn,
    keyForgotten: () => keyForgotten,
    /** What the engine does on a pull: merge the server's doc in, then write. */
    async pull() {
      const incoming = srv.get();
      if (!incoming) return;
      const merged = s.devicesSection.merge!(s.devicesSection.read(""), incoming);
      s.devicesSection.write("", merged);
      await settle();
    },
    push() {
      const value = s.devicesSection.read("");
      if (value) srv.put(s.mergeDevices, value);
    },
    /** A full round: pull, register or refresh, push, pull back. */
    async join() {
      await this.pull();
      s.touchOwnSession(true);
      this.push();
      await this.pull();
    },
  };
}

test("an older device can sign out a newer one, and the newer one obeys", async () => {
  const srv = server();
  const mac = device(srv);
  await mac.join();
  const air = device(srv);
  await air.join();
  await mac.pull();

  const fromMac = mac.s.listSessions().sessions;
  assert.equal(fromMac.length, 2);
  const airId = fromMac.find((x) => !x.current)!.id;
  assert.equal(fromMac.find((x) => !x.current)!.endable, true);

  assert.equal(mac.s.endSession(airId), true);
  mac.push();
  await air.pull();
  assert.equal(air.signedIn(), false, "the newer device signed itself out");
  assert.equal(air.keyForgotten(), true, "and forgot the vault key");
  await mac.pull();
  assert.equal(mac.s.listSessions().sessions.length, 1);
});

test("a newer device cannot sign out an older one, even by writing the request itself", async () => {
  const srv = server();
  const mac = device(srv);
  await mac.join();
  const thief = device(srv);
  await thief.join();

  const fromThief = thief.s.listSessions().sessions;
  const macId = fromThief.find((x) => !x.current)!.id;
  assert.equal(fromThief.find((x) => !x.current)!.endable, false);
  assert.equal(thief.s.endSession(macId), false);
  assert.equal(thief.s.endNewerSessions(), 0);

  // A modified client writes the end anyway, and claims to have signed in first.
  const doc = JSON.parse(thief.storage.getItem("harbor.sync.devices")!);
  const thiefId = fromThief.find((x) => x.current)!.id;
  doc.sessions[thiefId].signedInAt = 0;
  doc.sessions[macId] = {
    ...doc.sessions[macId],
    endedBy: thiefId,
    endedAt: Date.now() + 1,
    endReason: "signed-out",
    updatedAt: Date.now() + 1,
  };
  srv.put(thief.s.mergeDevices, doc);

  await mac.pull();
  assert.equal(mac.signedIn(), true, "the older device refuses");
  mac.push();
  await mac.pull();
  const mine = mac.s.listSessions().sessions.find((x) => x.current);
  assert.ok(mine, "and stays listed");
  // The refusal reaches the others too.
  await thief.pull();
  assert.ok(thief.s.listSessions().sessions.some((x) => x.id === macId));
});

test("an end is not undone by the ended device's own heartbeat written before it saw it", () => {
  const srv = server();
  const a = device(srv);
  const now = Date.now();
  const base = { name: "Mac", app: "Harbor", os: "macOS", signedInAt: now - 1000 };
  const ended = {
    id: "x",
    ...base,
    lastSeen: now - 500,
    updatedAt: now - 500,
    endedBy: "y",
    endedAt: now - 500,
  };
  const heartbeat = { id: "x", ...base, lastSeen: now, updatedAt: now };
  const merged = a.s.mergeDevices({ sessions: { x: ended } }, { sessions: { x: heartbeat } });
  assert.equal(merged.sessions.x.endedBy, "y");
  const refused = { ...heartbeat, endRefusedAt: now };
  const kept = a.s.mergeDevices({ sessions: { x: ended } }, { sessions: { x: refused } });
  assert.equal(kept.sessions.x.endedBy, null);
});

test("a write dated in the future does not win the merge", () => {
  const a = device(server());
  const now = Date.now();
  const base = { name: "Mac", app: "Harbor", os: "macOS", signedInAt: now };
  const real = { id: "x", ...base, lastSeen: now, updatedAt: now };
  const forged = { id: "x", ...base, name: "Forged", lastSeen: now, updatedAt: now + 3600_000 };
  assert.equal(
    a.s.mergeDevices({ sessions: { x: real } }, { sessions: { x: forged } }).sessions.x.name,
    "Mac",
  );
});

test("a forged inactivity end cannot sign out a device that is in use", async () => {
  const srv = server();
  const mac = device(srv);
  await mac.join();
  const thief = device(srv);
  await thief.join();
  const macId = thief.s.listSessions().sessions.find((x) => !x.current)!.id;
  const doc = JSON.parse(thief.storage.getItem("harbor.sync.devices")!);
  doc.sessions[macId] = {
    ...doc.sessions[macId],
    lastSeen: Date.now() - 400 * 24 * 3600_000,
    endedBy: "anyone",
    endedAt: Date.now(),
    endReason: "inactive",
    updatedAt: Date.now() + 1,
  };
  srv.put(thief.s.mergeDevices, doc);
  await mac.pull();
  assert.equal(mac.signedIn(), true, "it was used minutes ago, whatever the account says");
});

test("a device that really was idle past the limit signs itself out when it returns", async () => {
  const srv = server();
  const mac = device(srv);
  await mac.join();
  const old = device(srv);
  await old.join();
  // The old device was last used 200 days ago.
  for (const k of ["harbor.session.v1.acct"]) {
    const own = JSON.parse(old.storage.getItem(k)!);
    own.lastActive = Date.now() - 200 * 24 * 3600_000;
    old.storage.setItem(k, JSON.stringify(own));
  }
  await mac.pull();
  const oldId = mac.s.listSessions().sessions.find((x) => !x.current)!.id;
  const doc = JSON.parse(mac.storage.getItem("harbor.sync.devices")!);
  doc.sessions[oldId].lastSeen = Date.now() - 200 * 24 * 3600_000;
  mac.storage.setItem("harbor.sync.devices", JSON.stringify(doc));
  await mac.s.settleEnds();
  mac.push();
  await old.pull();
  assert.equal(old.signedIn(), false);
});

test("any device can mark an idle session ended, but the session itself decides", async () => {
  const srv = server();
  const mac = device(srv);
  await mac.join();
  const old = device(srv);
  await old.join();
  await mac.pull();
  const oldId = mac.s.listSessions().sessions.find((x) => !x.current)!.id;
  const doc = JSON.parse(mac.storage.getItem("harbor.sync.devices")!);
  doc.sessions[oldId].lastSeen = Date.now() - 8 * 24 * 3600_000;
  doc.autoEndDays = 7;
  doc.autoEndUpdatedAt = Date.now();
  mac.storage.setItem("harbor.sync.devices", JSON.stringify(doc));
  await mac.s.settleEnds();
  assert.equal(mac.s.listSessions().sessions.length, 1);
  mac.push();
  await old.pull();
  assert.equal(old.signedIn(), true, "it was in use a moment ago, so it refuses");
});

test("both Mac editions are one device in the list", async () => {
  const srv = server();
  const key = "harbor.device-session.v1.acct";
  const secrets = new Map([
    ["harbor.account.erased.swift", "[]"],
    [key, JSON.stringify({ id: "swift-one", signedInAt: 5 })],
  ]);
  const mac = device(srv, secrets);
  mac.storage.setItem(
    "harbor.session.v1.acct",
    JSON.stringify({ id: "own-one", signedInAt: 9, name: "Desk" }),
  );
  await mac.join();
  const listed = mac.s.listSessions().sessions;
  assert.deepEqual(
    listed.map((s) => [s.id, s.signedInAt, s.name, s.current]),
    [["swift-one", 5, "Desk", true]],
  );

  mac.s.dropOwnSession("acct");
  assert.equal(secrets.has(key), false, "signed out: the other edition starts a new one too");
  mac.s.touchOwnSession(true);
  const next = JSON.parse(mac.storage.getItem("harbor.session.v1.acct")!) as { id: string };
  assert.notEqual(next.id, "swift-one");
  assert.equal(JSON.parse(secrets.get(key)!).id, next.id, "a session begun here is left for it");
});

test("without the other edition nothing is left for it", async () => {
  const secrets = new Map<string, string>();
  await device(server(), secrets).join();
  assert.equal(secrets.size, 0);
});
