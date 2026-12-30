import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import type { Addon } from "../src/lib/addons.ts";

const URL_OF = (id: string) => `https://${id}.example.test/manifest.json`;
const addon = (id: string) =>
  ({
    transportUrl: URL_OF(id),
    manifest: { id, name: id, version: "1", types: ["movie"], resources: ["stream"] },
  }) as Addon;

/** The store with an account behind it: `null` for one that can't be read. */
function store(account: Addon[] | null, opts: { authKey?: string | null; writes?: boolean } = {}) {
  const saved: Addon[][] = [];
  const kept = new Map<string, string>();
  const localStorage = {
    getItem: (k: string) => kept.get(k) ?? null,
    setItem: (k: string, v: string) => void kept.set(k, v),
    removeItem: (k: string) => void kept.delete(k),
  };
  const cloud = { addons: account };
  const mocks: Record<string, unknown> = {
    "@/lib/safe-fetch": {
      safeFetch: async (url: string) =>
        Response.json(addon(new URL(url).host.split(".")[0]).manifest),
      safeFetchLocal: async () => null,
    },
    "@/lib/local-network": { isLocalNetworkUrl: () => false },
    "./auth": { readActiveStremioAuthKey: () => opts.authKey ?? null },
    "./addons": {
      getUserAddonsRaw: async () => cloud.addons,
      userAddons: async () => cloud.addons ?? [],
      setUserAddons: async (_key: string, next: Addon[]) => {
        saved.push(next);
        if (opts.writes === false) return false;
        cloud.addons = next;
        return true;
      },
    },
    "./addons-store/reorder": {
      applyOrderToItems: (list: unknown) => list,
      loadDisplayOrder: () => [],
      replaceUrlsInOrder: () => {},
      saveDisplayOrder: () => {},
    },
  };
  const exports = {} as typeof import("../src/lib/addon-store.ts");
  const compiled = ts.transpileModule(
    readFileSync(new URL("../src/lib/addon-store.ts", import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  new Function("require", "exports", "window", "localStorage", compiled)(
    (id: string) => {
      assert.ok(id in mocks, id);
      return mocks[id];
    },
    exports,
    { dispatchEvent() {}, addEventListener() {}, removeEventListener() {} },
    localStorage,
  );
  return { exports, saved, cloud };
}

const urls = (list: { transportUrl: string }[]) => list.map((a) => a.transportUrl);

test("without a Stremio login an add-on is the profile's own, and asks no account", async () => {
  const s = store([], {});
  const result = await s.exports.installFromUrl(URL_OF("one"));
  assert.equal(result.syncedToStremio, true, "nothing is left to save anywhere else");
  assert.deepEqual(urls(s.exports.loadInstalled()), [URL_OF("one")]);
  assert.deepEqual(s.saved, []);
});

test("an account that can't be read is not written over; the add-on stays on the device", async () => {
  const s = store(null, { authKey: "key" });
  const result = await s.exports.installFromUrl(URL_OF("one"));
  assert.equal(result.syncedToStremio, false);
  assert.deepEqual(s.saved, []);
  assert.deepEqual(urls(s.exports.loadInstalled()), [URL_OF("one")]);
});

test("an account that refuses it leaves the add-on on the device, once", async () => {
  const s = store([addon("two")], { authKey: "key", writes: false });
  await s.exports.installFromUrl(URL_OF("one"));
  const again = await s.exports.installFromUrl(URL_OF("one"));
  assert.equal(again.syncedToStremio, false);
  assert.deepEqual(urls(s.exports.loadInstalled()), [URL_OF("one")]);
});

test("once the account can be written, adding it again puts it there beside the others", async () => {
  const s = store(null, { authKey: "key" });
  await s.exports.installFromUrl(URL_OF("one"));
  s.cloud.addons = [addon("two")];
  const result = await s.exports.installFromUrl(URL_OF("one"));
  assert.equal(result.syncedToStremio, true);
  assert.deepEqual(urls(s.cloud.addons), [URL_OF("two"), URL_OF("one")]);
  assert.deepEqual(urls(s.exports.loadInstalled()), [URL_OF("one")]);
});
