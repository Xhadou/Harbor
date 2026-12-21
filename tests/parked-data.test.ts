// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";

/** Enough of IndexedDB for databases with one version and stores without key paths. */
function fakeIndexedDb() {
  const databases = new Map<string, Map<string, Map<unknown, unknown>>>();
  let broken = "";
  const request = <T>(result: T, before?: (r: any) => void) => {
    const r: any = { result, error: null };
    queueMicrotask(() => {
      before?.(r);
      r.onsuccess?.();
    });
    return r;
  };
  return {
    databases,
    breakWritesTo: (name: string) => (broken = name),
    api: {
      databases: async () => [...databases.keys()].map((name) => ({ name, version: 1 })),
      open(name: string) {
        const fresh = !databases.has(name);
        const stores = databases.get(name) ?? new Map<string, Map<unknown, unknown>>();
        databases.set(name, stores);
        const db = {
          get objectStoreNames() {
            return [...stores.keys()];
          },
          createObjectStore: (store: string) => stores.set(store, new Map()),
          close() {},
          transaction(_store: string, mode: string) {
            const fails = mode === "readwrite" && broken === name;
            const tx: any = {
              error: null,
              objectStore: (store: string) => {
                const rows = stores.get(store)!;
                return {
                  get: (key: unknown) => request(rows.get(key)),
                  getAll: () => request([...rows.values()]),
                  getAllKeys: () => request([...rows.keys()]),
                  clear: () => request(rows.clear()),
                  delete: (key: unknown) => request(rows.delete(key)),
                  put: (value: unknown, key: unknown) =>
                    request(fails ? undefined : rows.set(key, structuredClone(value))),
                };
              },
            };
            setTimeout(() => (fails ? tx.onabort?.() : tx.oncomplete?.()), 0);
            return tx;
          },
        };
        return request(db, (r) => fresh && r.onupgradeneeded?.());
      },
    },
  };
}

function storage() {
  const values = new Map<string, string>();
  return {
    getItem: (key: string) => values.get(key) ?? null,
    setItem: (key: string, value: string) => void values.set(key, String(value)),
    removeItem: (key: string) => void values.delete(key),
    clear: () => values.clear(),
    key: (index: number) => [...values.keys()][index] ?? null,
    get length() {
      return values.size;
    },
  };
}

const view = Object.assign(new EventTarget(), {
  setTimeout: globalThis.setTimeout,
  clearTimeout: globalThis.clearTimeout,
});
Object.assign(globalThis, {
  window: view,
  localStorage: storage(),
  sessionStorage: storage(),
});
const { settleOwnerChange, takeArrived, takeChangeFailed, staysWithDevice } =
  await import("../src/lib/account/parked-data.ts");
const auth = await import("../src/lib/theme-auth.ts");
const owner = await import("../src/lib/account/device-owner.ts");

const LIBRARY = "harbor-local-library";

function start() {
  Object.assign(globalThis, { localStorage: storage(), sessionStorage: storage() });
  const idb = fakeIndexedDb();
  Object.assign(globalThis, { indexedDB: idb.api });
  auth.reloadSession(true);
  idb.databases.set(LIBRARY, new Map([["library", new Map([["entries", ["mine"]]])]]));
  return idb;
}
const signIn = (id: string) =>
  auth.applyAuthResult({
    token: `token-${id}`,
    refresh: `refresh-${id}`,
    user: { id, username: id },
  });
const library = (idb: ReturnType<typeof fakeIndexedDb>) =>
  idb.databases.get(LIBRARY)?.get("library")?.get("entries");

/** What the app does around a sign-in that has to wait: load again, settle, load again. */
async function changeHands() {
  const again = await settleOwnerChange();
  auth.reloadSession(true);
  return again;
}

test("the first account to sign in takes up what is already here", async () => {
  const idb = start();
  localStorage.setItem("harbor.profiles.v1", "mine");
  signIn("a");
  assert.equal(await settleOwnerChange(), false);
  assert.equal(auth.currentAuthor()?.id, "a");
  assert.equal(localStorage.getItem("harbor.profiles.v1"), "mine");
  assert.deepEqual(library(idb), ["mine"]);
});

test("signing out and in again finds everything where it was", async () => {
  start();
  signIn("a");
  localStorage.setItem("harbor.sync.queue", "unsent");
  localStorage.removeItem(auth.SESSION_KEY);
  auth.reloadSession(true);
  signIn("a");
  assert.equal(owner.ownerChange(), null);
  assert.equal(localStorage.getItem("harbor.sync.queue"), "unsent");
});

test("another account finds nothing of the first, and the first gets all of it back", async () => {
  const idb = start();
  signIn("a");
  localStorage.setItem("harbor.profiles.v1", "of a");
  localStorage.setItem("harbor.sync.queue", "unsent of a");
  localStorage.setItem("harbor.auth.p1", "stremio of a");
  localStorage.setItem("harbor.discover.rows.v1", "a cache");
  localStorage.setItem("harbor.together.clientId", "this mac");
  localStorage.setItem("harbor.update.channel.v1", "stable");

  signIn("b");
  assert.equal(auth.currentAuthor()?.id, "a", "b does not meet a's things");
  assert.equal(await changeHands(), true);
  assert.equal(auth.currentAuthor()?.id, "b");
  assert.equal(takeArrived(), true);
  assert.equal(owner.deviceOwner(), "b");
  for (const key of ["harbor.profiles.v1", "harbor.sync.queue", "harbor.auth.p1"])
    assert.equal(localStorage.getItem(key), null, key);
  assert.equal(library(idb), undefined);
  assert.equal(localStorage.getItem("harbor.together.clientId"), "this mac");
  assert.equal(localStorage.getItem("harbor.update.channel.v1"), "stable");
  assert.equal(await settleOwnerChange(), false, "once is enough");

  localStorage.setItem("harbor.profiles.v1", "of b");
  signIn("a");
  assert.equal(await changeHands(), true);
  assert.equal(auth.currentAuthor()?.id, "a");
  assert.equal(localStorage.getItem("harbor.profiles.v1"), "of a");
  assert.equal(localStorage.getItem("harbor.sync.queue"), "unsent of a");
  assert.equal(localStorage.getItem("harbor.auth.p1"), "stremio of a");
  assert.equal(localStorage.getItem("harbor.discover.rows.v1"), null, "caches are not kept");
  assert.deepEqual(library(idb), ["mine"]);
  assert.deepEqual([...idb.databases.get("harbor-parked")!.get("accounts")!.keys()], ["b"]);
});

test("what cannot be put away stays, and the newcomer is turned back", async () => {
  const idb = start();
  signIn("a");
  localStorage.setItem("harbor.profiles.v1", "of a");
  localStorage.removeItem(auth.SESSION_KEY);
  idb.breakWritesTo("harbor-parked");
  signIn("b");
  assert.equal(await changeHands(), false);
  assert.equal(auth.currentAuthor(), null);
  assert.equal(takeChangeFailed(), true);
  assert.equal(takeChangeFailed(), false, "said once");
  assert.equal(localStorage.getItem("harbor.profiles.v1"), "of a");
  assert.deepEqual(library(idb), ["mine"]);
  assert.equal(owner.deviceOwner(), "a");
});

test("a quit in the middle is carried on without putting away what is left over it", async () => {
  const idb = start();
  signIn("a");
  localStorage.setItem("harbor.profiles.v1", "of a");
  localStorage.setItem("harbor.collections.v1", "of a");
  signIn("b");
  // Put away, and quit with the clearing half done.
  const api = idb.api;
  let opened = 0;
  Object.assign(globalThis, {
    indexedDB: {
      ...api,
      open: (name: string) => {
        if (name === LIBRARY && ++opened === 2) throw new Error("quit");
        return api.open(name);
      },
    },
  });
  await assert.rejects(settleOwnerChange());
  Object.assign(globalThis, { indexedDB: api });
  assert.equal(owner.ownerChange()?.stage, "parked");

  // Even the first account signing in again now has to wait for its own things.
  signIn("a");
  assert.deepEqual(owner.ownerChange(), { from: "a", to: "a", stage: "parked" });
  assert.equal(await changeHands(), true);
  assert.equal(auth.currentAuthor()?.id, "a");
  assert.equal(localStorage.getItem("harbor.profiles.v1"), "of a");
  assert.equal(localStorage.getItem("harbor.collections.v1"), "of a");
  assert.deepEqual(library(idb), ["mine"]);
});

test("deleting the account clears its things and keeps no copy", async () => {
  const idb = start();
  signIn("a");
  localStorage.setItem("harbor.profiles.v1", "of a");
  auth.forgetDeletedAccount();
  assert.equal(await changeHands(), true);
  assert.equal(localStorage.getItem("harbor.profiles.v1"), null);
  assert.equal(library(idb), undefined);
  assert.equal(owner.deviceOwner(), "");
  assert.equal(auth.currentAuthor(), null);
  assert.equal(takeArrived(), false);
  assert.equal(idb.databases.get("harbor-parked")?.get("accounts")?.size ?? 0, 0);
});

test("after a deletion, an account that was here before still gets its things back", async () => {
  const idb = start();
  signIn("b");
  localStorage.setItem("harbor.profiles.v1", "of b");
  signIn("a");
  await changeHands();
  auth.forgetDeletedAccount();
  await changeHands();
  signIn("b");
  assert.equal(auth.currentAuthor(), null, "its things are fetched first");
  assert.equal(await changeHands(), true);
  assert.equal(auth.currentAuthor()?.id, "b");
  assert.equal(localStorage.getItem("harbor.profiles.v1"), "of b");
  assert.deepEqual(library(idb), ["mine"]);
  // In place now, so signing in again is an ordinary sign-in.
  signIn("b");
  assert.equal(owner.ownerChange(), null);
});

test("a new account starts in the language that was on screen", async () => {
  start();
  signIn("a");
  signIn("b");
  await changeHands();
  assert.equal(JSON.parse(localStorage.getItem("harbor.settings.shared")!).uiLanguage, "en");
});

test("the sign-ins the change itself needs are never put away with an account", () => {
  for (const key of [auth.SESSION_KEY, "harbor.theme-session.arriving", "harbor.account.change"])
    assert.equal(staysWithDevice(key), true, key);
  for (const key of ["harbor.auth.p1", "harbor.trakt.session.v1", "harbor.sync.account"])
    assert.equal(staysWithDevice(key), false, key);
});
