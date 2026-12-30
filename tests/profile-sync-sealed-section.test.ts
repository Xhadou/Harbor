// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";
import { docKey } from "../src/lib/profile-sync/sections.ts";

type Sealed = typeof import("../src/lib/profile-sync/sealed-section.ts");
type Crypto = typeof import("../src/lib/profile-sync/vault-crypto.ts");

function load<T>(path: string, mocks: Record<string, unknown>, globals: Record<string, unknown>) {
  const output = ts.transpileModule(readFileSync(new URL(path, import.meta.url), "utf8"), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const module = { exports: {} };
  new Function("require", "module", "exports", ...Object.keys(globals), output)(
    (name: string) => {
      assert.ok(name in mocks, `Unexpected dependency: ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
    ...Object.values(globals),
  );
  return module.exports as T;
}

const crypto_ = load<Crypto>(
  "../src/lib/profile-sync/vault-crypto.ts",
  { "@/lib/secret-store": { getSecret: () => null, setSecret: () => {} } },
  {},
);
const KEY = crypto_.newVaultKey();

type Fit = (
  plain: unknown,
  budget: number,
  sizeOf: (plain: unknown) => Promise<number>,
) => Promise<{ payload: unknown; dropped: number } | null>;

/** A small section limit for the tests that need to go over one. */
const LIMIT = 2048;

/** One device: its own storage and stores, the account's key present or not. */
function device(opts: {
  hasKey: boolean;
  store?: Record<string, number>;
  compress?: boolean;
  fit?: Fit;
  limit?: number;
  threeWay?: boolean;
  idle?: (run: () => void, options: { timeout: number }) => number;
  cancelIdle?: (handle: number) => void;
}) {
  const data = new Map<string, string>();
  const storage = {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, String(v)),
    removeItem: (k: string) => void data.delete(k),
  };
  const state = {
    hasKey: opts.hasKey,
    store: { ...opts.store },
    dirty: [] as string[],
    notSyncing: new Set<string>(),
    seen: [] as unknown[],
  };
  const mod = load<Sealed>(
    "../src/lib/profile-sync/sealed-section.ts",
    {
      "@/lib/theme-auth": { subscribeAuthor: () => () => {} },
      "./id-map": { syncIdFor: (id: string) => `s-${id}` },
      "./limits": {
        sectionLimit: () => opts.limit ?? 96 * 1024,
        byteLength: (text: string) => new TextEncoder().encode(text).length,
      },
      "./roster-store": { readLocalRoster: () => [{ id: "kid" }] },
      "./scheduler": {
        markSectionDirty: (section: string, id?: string) => state.dirty.push(`${section}:${id}`),
      },
      "./sections": {
        docKey,
        isStructurallyEmpty: (v: unknown) => !v || Object.keys(v as object).length === 0,
      },
      "./status": {
        getSyncStatus: () => ({ lastPullAt: 0 }),
        subscribeSyncStatus: () => () => {},
        setNotSyncing: (id: string, on: boolean) =>
          on ? state.notSyncing.add(id) : state.notSyncing.delete(id),
      },
      "./vault-crypto": crypto_,
      "./vault-keys": {
        usableVaultKey: async () => (state.hasKey ? KEY : null),
        vaultAccountId: () => "acct",
      },
    },
    { localStorage: storage, requestIdleCallback: opts.idle, cancelIdleCallback: opts.cancelIdle },
  );
  const section = mod.makeSealedSection({
    section: "watching" as never,
    compress: opts.compress,
    fit: opts.fit,
    threeWay: opts.threeWay,
    readPlain: () => state.store,
    // Per title, the larger number wins.
    applyPlain: (_id, payload, seen) => {
      state.seen.push(seen);
      for (const [k, v] of Object.entries(payload as Record<string, number>)) {
        if (!(k in state.store) || v > state.store[k]) state.store[k] = v;
      }
    },
  });
  return { state, section, data, mod };
}

test("nothing readable leaves the device, and nothing leaves without the key", async () => {
  const a = device({ hasKey: true, store: { "tt1:1:2": 90 } });
  await a.section.refresh("kid");
  const sent = a.section.adapter.read("kid");
  assert.ok(crypto_.isSealedVault(sent));
  assert.equal(JSON.stringify(sent).includes("tt1"), false);
  assert.deepEqual(a.state.dirty, ["watching:kid"]);

  const locked = device({ hasKey: false, store: { tt9: 1 } });
  await locked.section.refresh("kid");
  assert.equal(locked.section.adapter.read("kid"), null);
  assert.deepEqual(locked.state.dirty, []);
});

test("an unchanged store is not sealed and sent again", async () => {
  const a = device({ hasKey: true, store: { x: 1 } });
  await a.section.refresh("kid");
  await a.section.refresh("kid");
  assert.equal(a.state.dirty.length, 1);
});

test("a document that arrives before the key is kept, and opened when the key arrives", async () => {
  const a = device({ hasKey: true, store: { film: 40 } });
  await a.section.refresh("kid");
  const sent = a.section.adapter.read("kid");

  const b = device({ hasKey: false });
  assert.equal(b.section.adapter.write("kid", sent), true);
  await b.section.openInbox("kid");
  assert.deepEqual(b.state.store, {}, "cannot be read yet");

  b.state.hasKey = true;
  await b.section.openInbox("kid");
  assert.deepEqual(b.state.store, { film: 40 });
  // It now holds exactly what the server has, so it has nothing to send back.
  assert.deepEqual(b.section.adapter.read("kid"), sent);
  assert.deepEqual(b.state.dirty, []);
});

test("what arrives is merged with what this device has, and the union goes back", async () => {
  const a = device({ hasKey: true, store: { film: 40 } });
  await a.section.refresh("kid");

  const b = device({ hasKey: true, store: { show: 7 } });
  b.section.adapter.write("kid", a.section.adapter.read("kid"));
  await b.section.openInbox("kid");
  assert.deepEqual(b.state.store, { show: 7, film: 40 });
  assert.deepEqual(b.state.dirty, ["watching:kid"]);

  a.section.adapter.write("kid", b.section.adapter.read("kid"));
  await a.section.openInbox("kid");
  assert.deepEqual(a.state.store, { film: 40, show: 7 });
  assert.equal(a.state.dirty.length, 1, "both hold the same now; nothing more to send");
});

test("a document sealed for another profile or section is not applied", async () => {
  const a = device({ hasKey: true, store: { film: 40 } });
  await a.section.refresh("kid");
  const b = device({ hasKey: true });
  b.section.adapter.write("other", a.section.adapter.read("kid"));
  await b.section.openInbox("other");
  assert.deepEqual(b.state.store, {});
});

test("a compressed section opens to the same contents and is smaller on the wire", async () => {
  const store = Object.fromEntries(
    Array.from({ length: 400 }, (_, i) => [`tt${1000 + i}|1|${i}`, 1]),
  );
  const plain = device({ hasKey: true, store });
  const packed = device({ hasKey: true, store, compress: true });
  await plain.section.refresh("kid");
  await packed.section.refresh("kid");
  const small = JSON.stringify(packed.section.adapter.read("kid")).length;
  assert.ok(small < JSON.stringify(plain.section.adapter.read("kid")).length / 2);

  const b = device({ hasKey: true, compress: true });
  b.section.adapter.write("kid", packed.section.adapter.read("kid"));
  await b.section.openInbox("kid");
  assert.deepEqual(b.state.store, store);
  assert.deepEqual(b.state.dirty, [], "an identical store is not sent back");
});

test("the same document arriving again on the next pull is not opened a second time", async () => {
  const a = device({ hasKey: true, store: { film: 40 } });
  await a.section.refresh("kid");
  const sent = a.section.adapter.read("kid");
  const b = device({ hasKey: true });
  b.section.adapter.write("kid", sent);
  await b.section.openInbox("kid");
  b.section.adapter.write("kid", sent);
  assert.equal(
    [...b.data.keys()].some((k) => k.includes("sealed-in")),
    false,
  );
});

/** Drops the smallest numbers first, a tenth at a time, until the seal fits. */
const dropSmallest: Fit = async (plain, budget, sizeOf) => {
  let current = { ...(plain as Record<string, number>) };
  let dropped = 0;
  while ((await sizeOf(current)) > budget) {
    const keys = Object.keys(current).sort((a, b) => current[a] - current[b]);
    if (keys.length === 0) return null;
    const n = Math.max(1, Math.ceil(keys.length / 10));
    for (const k of keys.slice(0, n)) delete current[k];
    current = { ...current };
    dropped += n;
  }
  return { payload: current, dropped };
};

const big = () => Object.fromEntries(Array.from({ length: 300 }, (_, i) => [`title-${i}`, i]));

test("a document over the section limit goes without its oldest entries, and says so", async () => {
  const a = device({ hasKey: true, store: big(), fit: dropSmallest, limit: LIMIT });
  await a.section.refresh("kid");
  const sent = a.section.adapter.read("kid");
  assert.ok(sent, "the newest still go");
  assert.ok(new TextEncoder().encode(JSON.stringify(sent)).length <= LIMIT * 0.95);
  assert.deepEqual(a.state.dirty, ["watching:kid"]);
  assert.deepEqual([...a.state.notSyncing], [docKey("watching" as never, "s-kid")]);

  const b = device({ hasKey: true });
  b.section.adapter.write("kid", sent);
  await b.section.openInbox("kid");
  assert.ok("title-299" in b.state.store && !("title-0" in b.state.store));

  // The same store again: nothing new to seal or send.
  await a.section.refresh("kid");
  assert.equal(a.state.dirty.length, 1);

  // Once it fits again, the warning goes.
  a.state.store = { "title-1": 1, "title-2": 2 };
  await a.section.refresh("kid");
  assert.equal(a.state.dirty.length, 2);
  assert.deepEqual([...a.state.notSyncing], []);
});

test("a document that cannot be made to fit is kept back, and says so", async () => {
  const a = device({ hasKey: true, store: big(), limit: LIMIT });
  await a.section.refresh("kid");
  assert.equal(a.section.adapter.read("kid"), null);
  assert.deepEqual(a.state.dirty, []);
  assert.deepEqual([...a.state.notSyncing], [docKey("watching" as never, "s-kid")]);
});

const pause = (ms = 20) => new Promise((resolve) => setTimeout(resolve, ms));

test("a scheduled reseal waits for the browser to be idle, for at most five seconds", async () => {
  const waiting: Array<{ run: () => void; timeout: number }> = [];
  const a = device({
    hasKey: true,
    store: { film: 40 },
    idle: (run, options) => waiting.push({ run, timeout: options.timeout }),
  });
  a.section.schedule("kid", 0);
  await pause();
  assert.equal(waiting.length, 1, "asked to run when idle");
  assert.equal(waiting[0].timeout, 5000);
  assert.deepEqual(a.state.dirty, [], "nothing sealed until then");
  waiting[0].run();
  // Sealing is real crypto work, so wait for the result instead of a fixed pause.
  for (let i = 0; i < 100 && a.state.dirty.length === 0; i++) await pause(20);
  assert.deepEqual(a.state.dirty, ["watching:kid"]);
});

test("without idle callbacks a scheduled reseal still runs", async () => {
  const a = device({ hasKey: true, store: { film: 40 } });
  a.section.schedule("kid", 0);
  // Sealing is real crypto work, so wait for the result instead of a fixed pause.
  for (let i = 0; i < 100 && a.state.dirty.length === 0; i++) await pause(20);
  assert.deepEqual(a.state.dirty, ["watching:kid"]);
});

test("the sealed document holds the store as it was, whatever order its keys come in", async () => {
  const store = { b: 2, a: 1 };
  const a = device({ hasKey: true, store });
  await a.section.refresh("kid");
  const sealed = a.section.adapter.read("kid");
  assert.ok(sealed && crypto_.isSealedVault(sealed));
  assert.deepEqual(await crypto_.openVault(KEY, "acct|s-kid|watching", sealed), store);
  assert.equal(JSON.stringify(sealed).length, 104, "the sealed size has not changed");

  a.state.store = { a: 1, b: 2 };
  await a.section.refresh("kid");
  assert.equal(a.state.dirty.length, 1, "the same contents in another order are not resent");
});

test("stopping drops a reseal that is waiting, whether for the debounce or for idle", async () => {
  const waiting = new Map<number, () => void>();
  const a = device({
    hasKey: true,
    store: { film: 40 },
    idle: (run) => waiting.set(waiting.size + 1, run).size,
    cancelIdle: (handle) => void waiting.delete(handle),
  });
  a.section.schedule("kid", 30);
  a.section.stop();
  await pause(60);
  assert.equal(waiting.size, 0, "stopped before the debounce ended: nothing asked for");

  a.section.schedule("kid", 0);
  await pause();
  assert.equal(waiting.size, 1);
  a.section.stop();
  assert.equal(waiting.size, 0, "stopped while waiting for idle: the callback is cancelled");
  await pause();
  assert.deepEqual(a.state.dirty, []);
});

test("a second change while a reseal waits for idle joins it", async () => {
  const waiting: Array<() => void> = [];
  const a = device({
    hasKey: true,
    store: { film: 40 },
    idle: (run) => waiting.push(run),
    cancelIdle: () => {},
  });
  a.section.schedule("kid", 0);
  await pause();
  a.section.schedule("kid", 0);
  await pause();
  assert.equal(waiting.length, 1, "one idle request, not two");
  waiting[0]();
  await pause();
  assert.deepEqual(a.state.dirty, ["watching:kid"]);
  // Once it has run, the next change asks again.
  a.section.schedule("kid", 0);
  await pause();
  assert.equal(waiting.length, 2);
});

test("what is compared with is what the server accepted, never a seal still waiting", async () => {
  const other = device({ hasKey: true, store: { c: 3 } });
  await other.section.refresh("kid");
  const theirs = other.section.adapter.read("kid");

  const a = device({ hasKey: true, store: { a: 1 }, threeWay: true });
  await a.section.refresh("kid");
  a.section.adapter.accepted!("kid", a.section.adapter.read("kid"));
  a.state.store.b = 2;
  await a.section.refresh("kid"); // sealed, not accepted
  a.section.adapter.write("kid", theirs);
  await a.section.openInbox("kid");
  assert.deepEqual(a.state.seen, [{ a: 1 }]);
});

test("a pull handing back this device's own seal shows the server has it", async () => {
  const other = device({ hasKey: true, store: { c: 3 } });
  await other.section.refresh("kid");

  const a = device({ hasKey: true, store: { a: 1 }, threeWay: true });
  await a.section.refresh("kid");
  a.section.adapter.write("kid", a.section.adapter.read("kid"));
  a.section.adapter.write("kid", other.section.adapter.read("kid"));
  await a.section.openInbox("kid");
  assert.deepEqual(a.state.seen, [{ a: 1 }]);
});

test("an app about to end seals a change that is still waiting", async () => {
  const idle: Array<() => void> = [];
  const a = device({
    hasKey: true,
    store: { film: 40 },
    idle: (run) => idle.push(run),
    cancelIdle: () => {},
  });
  a.section.schedule("kid", 15_000);
  await a.mod.sealWaiting();
  assert.ok(crypto_.isSealedVault(a.section.adapter.read("kid")));
  assert.deepEqual(a.state.dirty, ["watching:kid"]);

  a.state.store = { film: 90 };
  a.section.schedule("kid", 0);
  await new Promise((resolve) => setTimeout(resolve, 5));
  assert.equal(idle.length, 1, "past its delay, waiting for idle");
  await a.mod.sealWaiting();
  assert.equal(a.state.dirty.length, 2);
  await a.mod.sealWaiting();
  assert.equal(a.state.dirty.length, 2, "nothing waits any more");
});
