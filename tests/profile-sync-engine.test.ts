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
type PushWrite = import("../src/lib/profile-sync/types.ts").PushWrite;

/**
 * The engine with its real bookkeeping (queue, revs, parked, sections, status, limits) over
 * an in-memory storage, and a fake server behind `push`.
 */
function load() {
  const data = new Map<string, string>();
  const storage = {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, String(v)),
    removeItem: (k: string) => void data.delete(k),
  };
  const server = {
    push: async (_writes: PushWrite[]): Promise<PushResponse> => ({
      serverTime: "",
      results: [],
    }),
    sent: [] as PushWrite[][],
  };
  const mocks: Record<string, unknown> = {
    "@/lib/storage-recovery": {
      setItemWithRecovery: (k: string, v: string) => (storage.setItem(k, v), true),
    },
    "@/lib/theme-auth": { currentAuthor: () => ({ id: "acct" }) },
    "./client": {
      fetchSyncState: async () => ({ rev: 0, serverTime: "", docs: [] }),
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
    "./id-map": {
      knownSyncIds: () => ["s1"],
      localIdFor: (id: string) => (id === "s1" ? "p1" : null),
    },
    "./own-backend": { OWN_BACKEND_SECTIONS: new Set() },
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
