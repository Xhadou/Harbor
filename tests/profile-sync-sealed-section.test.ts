// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";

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

/** One device: its own storage and stores, the account's key present or not. */
function device(opts: { hasKey: boolean; store?: Record<string, number>; compress?: boolean }) {
  const data = new Map<string, string>();
  const storage = {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, String(v)),
    removeItem: (k: string) => void data.delete(k),
  };
  const state = { hasKey: opts.hasKey, store: { ...opts.store }, dirty: [] as string[] };
  const mod = load<Sealed>(
    "../src/lib/profile-sync/sealed-section.ts",
    {
      "@/lib/theme-auth": { subscribeAuthor: () => () => {} },
      "./id-map": { syncIdFor: (id: string) => `s-${id}` },
      "./roster-store": { readLocalRoster: () => [{ id: "kid" }] },
      "./scheduler": {
        markSectionDirty: (section: string, id?: string) => state.dirty.push(`${section}:${id}`),
      },
      "./sections": {
        isStructurallyEmpty: (v: unknown) => !v || Object.keys(v as object).length === 0,
      },
      "./status": { getSyncStatus: () => ({ lastPullAt: 0 }), subscribeSyncStatus: () => () => {} },
      "./vault-crypto": crypto_,
      "./vault-keys": {
        usableVaultKey: async () => (state.hasKey ? KEY : null),
        vaultAccountId: () => "acct",
      },
    },
    { localStorage: storage },
  );
  const section = mod.makeSealedSection({
    section: "watching" as never,
    compress: opts.compress,
    readPlain: () => state.store,
    // Per title, the larger number wins.
    applyPlain: (_id, payload) => {
      for (const [k, v] of Object.entries(payload as Record<string, number>)) {
        if (!(k in state.store) || v > state.store[k]) state.store[k] = v;
      }
    },
  });
  return { state, section, data };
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
