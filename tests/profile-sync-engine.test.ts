// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";

type Engine = typeof import("../src/lib/profile-sync/engine.ts");
type Status = typeof import("../src/lib/profile-sync/status.ts");
type Sections = typeof import("../src/lib/profile-sync/sections.ts");
type Queue = typeof import("../src/lib/profile-sync/queue.ts");
type Revs = typeof import("../src/lib/profile-sync/revs.ts");
type Parked = typeof import("../src/lib/profile-sync/parked.ts");
type PushResponse = import("../src/lib/profile-sync/types.ts").PushResponse;
type SyncDoc = import("../src/lib/profile-sync/types.ts").SyncDoc;
type PushWrite = import("../src/lib/profile-sync/types.ts").PushWrite;

/**
 * The engine with its real bookkeeping (queue, revs, parked, sections, status, limits) over
 * an in-memory storage, and a fake server behind `push`.
 */
function load(options: { wire?: boolean } = {}) {
  const data = new Map<string, string>();
  const storage = {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, String(v)),
    removeItem: (k: string) => void data.delete(k),
    key: (i: number) => [...data.keys()][i] ?? null,
    get length() {
      return data.size;
    },
  };
  const server = {
    push: async (_writes: PushWrite[]): Promise<PushResponse> => ({
      serverTime: "",
      results: [],
    }),
    sent: [] as PushWrite[][],
    /** With `wire`, what the service answers a push with, as parsed JSON. */
    post: async (_body: { writes: PushWrite[] }): Promise<unknown> => ({ results: [] }),
  };
  const state: { docs: SyncDoc[] } = { docs: [] };
  const account = { id: "acct" };
  const wired: Record<string, unknown> = {
    "@/lib/config/endpoints": { HARBOR_API_BASE: "https://h", HARBOR_VAULT_SYNC_BASE: "https://h" },
    "@/lib/social/client": {
      socialGet: async () => ({ docs: [] }),
      socialPost: async (_path: string, body: { writes: PushWrite[] }) => {
        server.sent.push(body.writes);
        return server.post(body);
      },
    },
    "@/lib/theme-auth": {
      currentAuthor: () => ({ id: "acct" }),
      authToken: () => "t",
      refreshTokenValue: () => "r",
    },
    "./own-backend": {
      OWN_BACKEND_SECTIONS: new Set(),
      isOwnBackendKey: () => false,
      ownGet: async () => ({ docs: [] }),
      ownPost: async () => ({ results: [] }),
    },
  };
  const mocks: Record<string, unknown> = {
    "@/lib/storage-recovery": {
      setItemWithRecovery: (k: string, v: string) => (storage.setItem(k, v), true),
    },
    "@/lib/theme-auth": { currentAuthor: () => account },
    ...(options.wire ? wired : {}),
    ...(options.wire
      ? {}
      : {
          "./client": {
            fetchSyncState: async () => ({ rev: 0, serverTime: "", docs: state.docs }),
            httpStatusOf: (e: { status?: number }) => e?.status ?? 0,
            isAuthFailure: () => false,
            isRateLimited: () => false,
            isRejection: (e: { status?: number }) => e?.status === 413 || e?.status === 422,
            pushSyncWrites: (writes: PushWrite[]) => {
              server.sent.push(writes);
              return server.push(writes);
            },
            rejectedKeyOf: (e: { body?: { key?: string } }) => e?.body?.key ?? "",
            resultKey: (r: { key?: string }) => r.key ?? "",
            syncArm: () => "ok",
          },
        }),
    "./id-map": {
      knownSyncIds: () => ["s1"],
      localIdFor: (id: string) => ({ s1: "p1", s2: "p2", s3: "p3" })[id] ?? null,
      syncIdFor: (id: string) => ({ p1: "s1", p2: "s2", p3: "s3" })[id] ?? null,
    },
    ...(options.wire ? {} : { "./own-backend": { OWN_BACKEND_SECTIONS: new Set() } }),
    "./roster-section": {
      clearRosterSectionState: () => {},
      seedRosterFromLocal: () => {},
      setRosterFirstPull: () => {},
    },
    "./roster-store": { rosterWired: () => false },
  };
  const real = new Map<string, unknown>();
  const require = (name: string): unknown => {
    if (name in mocks) return mocks[name];
    assert.ok(name.startsWith("./"), `Unexpected dependency: ${name}`);
    if (!real.has(name)) {
      const output = ts.transpileModule(
        readFileSync(
          new URL(`../src/lib/profile-sync/${name.slice(2)}.ts`, import.meta.url),
          "utf8",
        ),
        { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
      ).outputText;
      const module = { exports: {} };
      real.set(name, module.exports);
      new Function("require", "module", "exports", "localStorage", output)(
        require,
        module,
        module.exports,
        storage,
      );
      real.set(name, module.exports);
    }
    return real.get(name);
  };
  return {
    engine: require("./engine") as Engine,
    status: require("./status") as Status,
    sections: require("./sections") as Sections,
    queue: require("./queue") as Queue,
    revs: require("./revs") as Revs,
    parked: require("./parked") as Parked,
    server,
    state,
    storage,
    account,
  };
}

test("a document too large for the account is set aside and shown, until one fits", async () => {
  const { engine, status, sections, queue, revs, parked, server } = load();
  let value: unknown = { rows: "x".repeat(40 * 1024) };
  sections.registerSection("settings", {
    read: () => value,
    write: () => true,
  });
  revs.markHydrated("s1:settings");
  queue.enqueueDirty("s1:settings");

  await engine.runPush();
  assert.equal(server.sent.length, 0, "nothing the server refuses is sent");
  assert.ok(parked.readParked("s1:settings"));
  assert.equal(status.getSyncStatus().notSyncing, 1);

  value = { rows: "small" };
  server.push = async (writes) => ({
    serverTime: "",
    results: writes.map((w) => ({ key: w.key, ok: true as const, rev: 2 })),
  });
  queue.enqueueDirty("s1:settings");
  await engine.runPush();
  assert.equal(server.sent.length, 1);
  assert.equal(status.getSyncStatus().notSyncing, 0);
});

test("a section that is repaired takes in what the repair says and sends what it then holds", async () => {
  const { engine, sections, queue, revs, server, state } = load();
  let value: Record<string, unknown> = { a: 1, b: 2 };
  let repairs = 1;
  sections.registerSection("settings", {
    read: () => value,
    write: (_id, next) => void (value = { ...value, ...(next as object) }),
    repair: (_id, _doc, arriving) => {
      assert.equal(arriving.seen, false);
      return repairs-- > 0 ? { b: 3 } : null;
    },
  });
  revs.bindAccount("acct");
  state.docs = [{ key: "s1:settings", rev: 7, at: "", value: { b: 3 } }];
  await engine.runPull();
  assert.deepEqual(value, { a: 1, b: 3 });
  assert.equal(revs.revOf("s1:settings"), 7);
  server.push = async (writes) => ({
    serverTime: "",
    results: writes.map((w) => ({ key: w.key, ok: true as const, rev: 8 })),
  });
  await engine.runPush();
  assert.deepEqual(server.sent.at(-1), [{ key: "s1:settings", baseRev: 7, value: { a: 1, b: 3 } }]);
  assert.equal(queue.queueSize(), 0);
});

test("a batch the server refuses as too large shows the write it set aside", async () => {
  const { engine, status, sections, queue, revs, parked, server } = load();
  sections.registerSection("settings", { read: () => ({ a: 1 }), write: () => true });
  revs.markHydrated("s1:settings");
  queue.enqueueDirty("s1:settings");
  server.push = async () => {
    throw Object.assign(new Error("too_large"), { status: 413, body: { key: "s1:settings" } });
  };
  const outcome = await engine.runPush();
  assert.deepEqual(outcome, { ok: false, reason: "server" });
  assert.ok(parked.readParked("s1:settings"));
  assert.equal(status.getSyncStatus().notSyncing, 1);

  // Signing in to another account starts over.
  engine.resetSyncState();
  assert.equal(status.getSyncStatus().notSyncing, 0);
});

test("a conflict that finds no document keeps this device's section and resends it at revision 0", async () => {
  const { engine, sections, queue, revs, parked, server } = load();
  const written: unknown[] = [];
  sections.registerSection("settings", {
    read: () => ({ theme: "dark" }),
    write: (_id, v) => (written.push(v), true),
  });
  revs.markHydrated("s1:settings");
  revs.setRev("s1:settings", 5);
  queue.enqueueDirty("s1:settings");
  // The document was cleared on the server since this device last saw revision 5.
  server.push = async (writes) => ({
    serverTime: "",
    results: writes.map((w) => ({
      key: w.key,
      ok: false as const,
      current: { key: w.key, rev: 0, at: "", value: null },
    })),
  });
  assert.deepEqual(await engine.runPush(), { ok: true, accepted: 0, rejected: 1 });
  assert.deepEqual(written, [], "nothing is written over the section");
  assert.equal(parked.readParked("s1:settings"), null, "nothing lost to park");
  assert.equal(revs.revOf("s1:settings"), 0);

  server.push = async (writes) => ({
    serverTime: "",
    results: writes.map((w) => ({ key: w.key, ok: true as const, rev: 1 })),
  });
  await engine.runPush();
  assert.deepEqual(server.sent.at(-1), [
    { key: "s1:settings", baseRev: 0, value: { theme: "dark" } },
  ]);
});

test("the service's own answer for a cleared document recreates it at revision 0, not as a blank section", async () => {
  const { engine, sections, queue, revs, parked, server } = load({ wire: true });
  const written: unknown[] = [];
  sections.registerSection("settings", {
    read: () => ({ theme: "dark" }),
    write: (_id, v) => (written.push(v), true),
  });
  revs.markHydrated("s1:settings");
  revs.setRev("s1:settings", 5);
  queue.enqueueDirty("s1:settings");
  // What the service sends for a document that is not there, as the wire carries it.
  server.post = async (body) =>
    JSON.parse(
      JSON.stringify({
        serverTime: "2026-12-12T00:00:00.000Z",
        results: body.writes.map((w) => ({
          key: w.key,
          ok: false,
          current: { key: w.key, rev: 0, at: "", value: null },
        })),
      }),
    );
  assert.deepEqual(await engine.runPush(), { ok: true, accepted: 0, rejected: 1 });
  assert.deepEqual(written, [], "the null is never written over the section");
  assert.equal(parked.readParked("s1:settings"), null);
  assert.equal(revs.revOf("s1:settings"), 0);

  server.post = async (body) => ({
    serverTime: "",
    results: body.writes.map((w) => ({ key: w.key, ok: true, rev: 1 })),
  });
  assert.deepEqual(await engine.runPush(), { ok: true, accepted: 1, rejected: 0 });
  assert.deepEqual(server.sent.at(-1), [
    { key: "s1:settings", baseRev: 0, value: { theme: "dark" } },
  ]);
  assert.equal(revs.revOf("s1:settings"), 1);
});

test("after a pull an account section learns whether the server holds it", async () => {
  const { engine, sections, queue } = load();
  const told: boolean[] = [];
  sections.registerSection("vaultkeys", {
    read: () => null,
    write: () => true,
    afterPull: (held) => void told.push(held),
  });
  await engine.runPull();
  assert.deepEqual(told, [false]);

  // One waiting to be sent counts as held: nothing may be dropped or made over it.
  queue.enqueueDirty("account:vaultkeys");
  await engine.runPull();
  assert.deepEqual(told, [false, true]);
});

test("a section is told which of its documents the server accepted", async () => {
  const { engine, sections, queue, revs, server } = load();
  const taken: unknown[] = [];
  sections.registerSection("settings", {
    read: () => ({ a: 1 }),
    write: () => true,
    accepted: (profileId, value) => void taken.push([profileId, value]),
  });
  revs.markHydrated("s1:settings");
  queue.enqueueDirty("s1:settings");
  server.push = async (writes) => ({
    serverTime: "",
    results: writes.map((w) => ({ key: w.key, ok: true as const, rev: 2 })),
  });
  await engine.runPush();
  assert.deepEqual(taken, [["p1", { a: 1 }]]);
});

test("a section that keeps this device's unsent changes sends them again after losing to another", async () => {
  const { engine, sections, queue, revs, parked, server, state } = load();
  let value: Record<string, unknown> = { a: 1, b: 1 };
  const agreed: unknown[] = [];
  sections.registerSection("settings", {
    read: () => value,
    write: (_id, next) => void (value = next as Record<string, unknown>),
    keep: (_id, doc) => ({ ...(doc as object), a: value.a }),
    agreed: (_id, doc) => void agreed.push(doc),
  });
  state.docs = [{ key: "s1:settings", rev: 1, at: "", value: { a: 1, b: 1 } }];
  await engine.runPull();
  value = { ...value, a: 2 };
  queue.enqueueDirty("s1:settings");
  server.push = async (writes) => ({
    serverTime: "",
    results: writes.map((w) =>
      w.baseRev === 2
        ? { key: w.key, ok: true as const, rev: 3 }
        : {
            key: w.key,
            ok: false as const,
            current: { key: w.key, rev: 2, at: "", value: { a: 1, b: 2 } },
          },
    ),
  });
  await engine.runPush();
  assert.deepEqual(value, { a: 2, b: 2 });
  assert.equal(parked.readParked("s1:settings"), null);
  await engine.runPush();
  assert.deepEqual(server.sent.at(-1), [{ key: "s1:settings", baseRev: 2, value: { a: 2, b: 2 } }]);
  assert.equal(revs.revOf("s1:settings"), 3);
  assert.equal(queue.queueSize(), 0);
  assert.deepEqual(agreed, [
    { a: 1, b: 1 },
    { a: 1, b: 2 },
    { a: 2, b: 2 },
  ]);

  // The same on a pull.
  value = { a: 5, b: 2 };
  queue.enqueueDirty("s1:settings");
  state.docs = [{ key: "s1:settings", rev: 4, at: "", value: { a: 2, b: 7 } }];
  await engine.runPull();
  assert.deepEqual(value, { a: 5, b: 7 });
  assert.equal(queue.queueSize(), 1);
});

test("signing in to an account takes its document whole", async () => {
  const { engine, sections, state } = load();
  let value: Record<string, unknown> = { a: 2 };
  sections.registerSection("settings", {
    read: () => value,
    write: (_id, next) => void (value = next as Record<string, unknown>),
    keep: () => assert.fail("nothing was agreed with this account yet"),
  });
  state.docs = [{ key: "s1:settings", rev: 1, at: "", value: { a: 1 } }];
  await engine.runPull();
  assert.deepEqual(value, { a: 1 });
});

const accept = async (writes: PushWrite[]): Promise<PushResponse> => ({
  serverTime: "",
  results: writes.map((w) => ({ key: w.key, ok: true as const, rev: 50 })),
});

test("a repair that could not be written is tried again, and does not end the pull", async () => {
  const { engine, sections, state, revs } = load();
  let value: Record<string, unknown> = { a: 1 };
  let fail: "refuse" | "throw" | null = "throw";
  const agreed: unknown[] = [];
  sections.registerSection("settings", {
    read: () => value,
    write: (_id, next) => {
      if (fail === "throw") throw new Error("store not ready");
      if (fail) return false;
      value = { ...value, ...(next as object) };
    },
    repair: () => (agreed.length === 0 ? { b: 3 } : null),
    agreed: (_id, doc) => void agreed.push(doc),
  });
  revs.bindAccount("acct");
  state.docs = [{ key: "s1:settings", rev: 7, at: "", value: { a: 0, b: 3 } }];
  assert.equal((await engine.runPull()).ok, true);
  fail = "refuse";
  await engine.runPull();
  assert.deepEqual([value, revs.revOf("s1:settings"), agreed], [{ a: 1 }, 0, []]);
  fail = null;
  await engine.runPull();
  assert.deepEqual([value, agreed], [{ a: 1, b: 3 }, [{ a: 0, b: 3 }]]);
});

test("another account gets nothing of what the last one had", async () => {
  const { engine, sections, state, revs, queue, storage, account } = load();
  let value: Record<string, unknown> = { a: 2 };
  sections.registerSection("settings", {
    read: () => value,
    write: (_id, next) => void (value = next as Record<string, unknown>),
    repair: () => assert.fail("a repair is for the account the changes were made in"),
    agreed: () => storage.setItem("harbor.sync.settings.agreed.p1", "new"),
  });
  revs.bindAccount("acct");
  storage.setItem("harbor.sync.settings.agreed.p1", "old");
  storage.setItem("harbor.sync.settings.agreed.p2", "old");
  account.id = "other";
  state.docs = [{ key: "s1:settings", rev: 1, at: "", value: { a: 1 } }];
  await engine.runPull();
  assert.deepEqual(value, { a: 1 });
  assert.equal(queue.queueSize(), 0);
  assert.equal(storage.getItem("harbor.sync.settings.agreed.p1"), "new");
  assert.equal(storage.getItem("harbor.sync.settings.agreed.p2"), null);
});

test("a change that was kept on a pull is sent even when nothing had queued it", async () => {
  const { engine, sections, state, revs, queue, server } = load();
  let value: Record<string, unknown> = { a: 2, b: 1 };
  sections.registerSection("settings", {
    read: () => value,
    write: (_id, next) => void (value = next as Record<string, unknown>),
    keep: (_id, doc) => ({ ...(doc as object), a: 2 }),
  });
  revs.bindAccount("acct");
  state.docs = [{ key: "s1:settings", rev: 4, at: "", value: { b: 5, a: 1 } }];
  await engine.runPull();
  assert.equal(queue.queueSize(), 1);
  server.push = accept;
  await engine.runPush();
  assert.deepEqual(server.sent.at(-1), [{ key: "s1:settings", baseRev: 4, value: { b: 5, a: 2 } }]);

  state.docs = [{ key: "s1:settings", rev: 51, at: "", value: { a: 2, b: 6 } }];
  await engine.runPull();
  assert.equal(queue.queueSize(), 0, "nothing was kept, so nothing is sent");
});

test("a change made while a push is on its way is sent after it", async () => {
  const { engine, sections, revs, queue, server } = load();
  let value: Record<string, unknown> = { a: 1 };
  sections.registerSection("settings", { read: () => value, write: () => true });
  revs.markHydrated("s1:settings");
  queue.enqueueDirty("s1:settings");
  server.push = async (writes) => {
    value = { a: 2 };
    queue.enqueueDirty("s1:settings");
    return accept(writes);
  };
  await engine.runPush();
  assert.equal(queue.queueSize(), 1);
  server.push = accept;
  await engine.runPush();
  assert.deepEqual(server.sent.at(-1), [{ key: "s1:settings", baseRev: 50, value: { a: 2 } }]);
  assert.equal(queue.queueSize(), 0);

  // A reset that something was chosen after.
  queue.enqueueClear("s1:settings");
  server.push = async (writes) => {
    value = { a: 3 };
    queue.enqueueDirty("s1:settings");
    return accept(writes);
  };
  await engine.runPush();
  assert.deepEqual(queue.queueEntries(), [{ key: "s1:settings" }]);
});

test("of a section's documents the one written last is taken in last", async () => {
  const { engine, sections, state } = load();
  const written: string[] = [];
  sections.registerSection("settings", {
    read: () => null,
    write: (id) => void written.push(id),
  });
  state.docs = ["s1", "s2", "s3"].map((id, i) => ({
    key: `${id}:settings`,
    rev: 1,
    at: `2026-12-2${5 - i}T10:00:00.000Z`,
    value: { a: id },
  }));
  await engine.runPull();
  assert.deepEqual(written, ["p3", "p2", "p1"]);
});

test("a copy that differs without a change waiting is not taken for a change", async () => {
  const { engine, sections, state, revs, queue } = load();
  const agreed: unknown[] = [];
  sections.registerSection("settings", {
    read: () => ({ a: "old" }),
    write: () => assert.fail("this device may know better, so it is left alone"),
    agreed: (_id, doc) => void agreed.push(doc),
  });
  revs.bindAccount("acct");
  revs.setRev("s1:settings", 3);
  state.docs = [{ key: "s1:settings", rev: 3, at: "", value: { a: "new" } }];
  await engine.runPull();
  assert.deepEqual(agreed, []);
  queue.enqueueDirty("s1:settings");
  await engine.runPull();
  assert.deepEqual(agreed, [{ a: "new" }]);
});
