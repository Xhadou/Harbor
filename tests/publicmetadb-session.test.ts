import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

const BASE = "harbor.publicmetadb.session.v1";
const SESSION = { apiKey: "pm-testkey", username: "fixture", validatedAt: 123 };

function fixture(initial: Record<string, string> = {}) {
  const disk = { ...initial };
  const listeners = new Map<string, Set<() => void>>();
  const local = new Map<string, string>();
  const timers: Array<() => void> = [];
  let profile = "p1";
  const window = {
    addEventListener(name: string, fn: () => void) {
      if (!listeners.has(name)) listeners.set(name, new Set());
      listeners.get(name)!.add(fn);
    },
    removeEventListener: (name: string, fn: () => void) => listeners.get(name)?.delete(fn),
    dispatchEvent(event: Event) {
      for (const fn of listeners.get(event.type) ?? []) fn();
      return true;
    },
    setTimeout: (fn: () => void) => timers.push(fn),
    clearTimeout: () => {},
  };
  const localStorage = {
    get length() {
      return local.size;
    },
    key: (i: number) => [...local.keys()][i] ?? null,
    getItem: (key: string) => local.get(key) ?? null,
    setItem: (key: string, value: string) => local.set(key, value),
    removeItem: (key: string) => local.delete(key),
  };
  const profiles = {
    activeProfileId: () => profile,
    activeProfileIsPrimary: () => profile === "p1",
  };
  // p2 is from before profiles chose (uses the primary's by default), p3 is newer (its own).
  const roster = [
    { id: "p1", name: "Main", isPrimary: true, createdAt: 0 },
    { id: "p2", name: "Older", isPrimary: false, createdAt: 0 },
    { id: "p3", name: "Newer", isPrimary: false, createdAt: Date.UTC(2027, 0, 1) },
  ];
  const load = (file: string, mocks: Record<string, unknown>) => {
    const output = ts.transpileModule(readFileSync(file, "utf8"), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
    }).outputText;
    const api: any = {};
    new Function("require", "exports", "window", "localStorage", output)(
      (name: string) => {
        assert.ok(name in mocks, `Unexpected dependency ${name}`);
        return mocks[name];
      },
      api,
      window,
      localStorage,
    );
    return api;
  };
  const secrets = load("src/lib/secret-store.ts", {
    "@tauri-apps/api/core": {
      invoke: async (command: string, args?: { content: string }) => {
        if (command === "secrets_read") return JSON.stringify(disk);
        assert.equal(command, "secrets_write");
        for (const key of Object.keys(disk)) delete disk[key];
        Object.assign(disk, JSON.parse(args!.content));
      },
    },
  });
  const signins = load("src/lib/profile-sync/account-signins.ts", {
    "@/lib/active-profile-id": profiles,
    "@/lib/profile-sync/roster-store": { readLocalRoster: () => roster },
    "@/lib/secret-store": secrets,
  });
  const session = load("src/lib/publicmetadb/session.ts", {
    "@/lib/profile-sync/account-signins": signins,
    "@/lib/secret-store": secrets,
  });
  return {
    session,
    secrets,
    signins,
    disk,
    timers,
    selectProfile(next: string) {
      profile = next;
      session.resetForProfile();
    },
  };
}

test("PMDB restores the saved session after an early startup read cached signed out", async () => {
  const h = fixture({ [`${BASE}.p1`]: JSON.stringify(SESSION) });
  assert.equal(h.session.getSession(), null);
  await h.secrets.loadSecrets();
  assert.deepEqual(h.session.getSession(), SESSION);
  assert.equal(h.session.isAuthenticated(), true);
});

test("loading persisted PMDB credentials notifies mounted session subscribers", async () => {
  const h = fixture({ [`${BASE}.p1`]: JSON.stringify(SESSION) });
  h.session.getSession();
  let restored = false;
  h.session.subscribeSession(() => {
    restored = h.session.isAuthenticated();
  });
  await h.secrets.loadSecrets();
  assert.equal(restored, true);
});

test("PMDB credentials persist without a debounce timer and restore on the next boot", async () => {
  const h = fixture();
  await h.secrets.loadSecrets();
  h.session.setSession(SESSION);
  assert.equal(h.timers.length, 0);
  await Promise.resolve();
  await Promise.resolve();
  // The primary's own connection.
  assert.equal(h.disk[`${BASE}.p1`], JSON.stringify(SESSION));
  const restarted = fixture(h.disk);
  assert.equal(restarted.session.getSession(), null);
  await restarted.secrets.loadSecrets();
  assert.deepEqual(restarted.session.getSession(), SESSION);
});

test("an older profile uses the primary's PMDB connection, a newer one its own until it chooses", async () => {
  const h = fixture({ [`${BASE}.p1`]: JSON.stringify(SESSION) });
  await h.secrets.loadSecrets();
  assert.deepEqual(h.session.getSession(), SESSION);
  h.selectProfile("p2");
  assert.deepEqual(h.session.getSession(), SESSION);
  h.selectProfile("p3");
  assert.equal(h.session.getSession(), null);
  h.signins.setSource("p3", BASE, "primary");
  h.session.resetForProfile();
  assert.deepEqual(h.session.getSession(), SESSION);
});

test("a profile's own disconnect leaves the primary's connection alone, and sticks", async () => {
  const own = { ...SESSION, apiKey: "pm-own" };
  const h = fixture({
    [`${BASE}.p1`]: JSON.stringify(SESSION),
    [`${BASE}.p3`]: JSON.stringify(own),
  });
  await h.secrets.loadSecrets();
  h.selectProfile("p3");
  assert.deepEqual(h.session.getSession(), own);
  h.session.setSession(null);
  await h.secrets.flushSecrets();
  const restarted = fixture(h.disk);
  await restarted.secrets.loadSecrets();
  assert.deepEqual(restarted.session.getSession(), SESSION);
  restarted.selectProfile("p3");
  assert.equal(restarted.session.getSession(), null);
});

test("a device-wide connection from an older build becomes the primary's", async () => {
  const h = fixture({ [BASE]: JSON.stringify(SESSION) });
  await h.secrets.loadSecrets();
  assert.deepEqual(h.session.getSession(), SESSION);
  await h.secrets.flushSecrets();
  assert.equal(h.disk[BASE], undefined);
  assert.equal(h.disk[`${BASE}.p1`], JSON.stringify(SESSION));
});
