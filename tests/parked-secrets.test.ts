// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";

/** The app as installed: sign-ins live in the store Rust keeps, not in browser storage. */
class Storage {
  values = new Map<string, string>();
  getItem(key: string) {
    return this.values.get(key) ?? null;
  }
  setItem(key: string, value: string) {
    this.values.set(key, String(value));
  }
  removeItem(key: string) {
    this.values.delete(key);
  }
  clear() {
    this.values.clear();
  }
  key(index: number) {
    return [...this.values.keys()][index] ?? null;
  }
  get length() {
    return this.values.size;
  }
}
const disk: Record<string, string> = { secrets: "{}", settings: "" };
let refuses = false;
const invoke = async (command: string, args?: { content?: string }) => {
  if (command === "secrets_read") return disk.secrets;
  if (command === "settings_read") return disk.settings;
  if (refuses && command === "secrets_write") throw new Error("keychain");
  if (command === "secrets_write") disk.secrets = args!.content!;
  if (command === "settings_write") disk.settings = args!.content!;
  return null;
};
const rows = new Map<string, unknown>();
const answer = <T>(result: T) => {
  const request: any = { result };
  queueMicrotask(() => request.onsuccess?.());
  return request;
};
const store = {
  get: (key: string) => answer(rows.get(key)),
  put: (value: unknown, key: string) => answer(rows.set(key, structuredClone(value))),
  delete: (key: string) => answer(rows.delete(key)),
};
Object.assign(globalThis, {
  Storage,
  localStorage: new Storage(),
  sessionStorage: new Storage(),
  window: Object.assign(new EventTarget(), {
    setTimeout: globalThis.setTimeout,
    clearTimeout: globalThis.clearTimeout,
    __TAURI_INTERNALS__: { invoke },
  }),
  indexedDB: {
    databases: async () => [],
    open: () =>
      answer({
        close() {},
        transaction() {
          const transaction: any = { objectStore: () => store };
          setTimeout(() => transaction.oncomplete?.(), 0);
          return transaction;
        },
      }),
  },
});
const { loadSecrets, flushSecrets, setSecret } = await import("../src/lib/secret-store.ts");
const { settleOwnerChange, takeChangeFailed } = await import("../src/lib/account/parked-data.ts");
const auth = await import("../src/lib/theme-auth.ts");
await loadSecrets();

const saved = () => JSON.parse(disk.secrets) as Record<string, string>;
const signIn = (id: string) =>
  auth.applyAuthResult({
    token: `token-${id}`,
    refresh: `refresh-${id}`,
    user: { id, username: id },
  });
async function changeHands() {
  const again = await settleOwnerChange();
  auth.reloadSession(true);
  return again;
}

test("sign-ins change hands inside the secret store and never touch browser storage", async () => {
  signIn("a");
  localStorage.setItem("harbor.auth.p1", "stremio of a");
  localStorage.setItem("harbor.profiles.v1", "of a");
  signIn("b");
  assert.equal(await changeHands(), true);
  assert.equal(auth.currentAuthor()?.id, "b");
  assert.equal(localStorage.getItem("harbor.auth.p1"), null);
  assert.equal(saved()["harbor.auth.p1"], undefined);
  assert.equal(JSON.parse(saved()["harbor.parked-secrets.v1.a"])["harbor.auth.p1"], "stremio of a");
  const written = JSON.stringify([
    [...(localStorage as unknown as Storage).values],
    [...rows.values()],
  ]);
  assert.equal(/stremio of a|token-/.test(written), false, written);
  assert.equal(disk.settings.includes("uiLanguage"), true, "a's settings are off the disk copy");

  signIn("a");
  await changeHands();
  assert.equal(localStorage.getItem("harbor.auth.p1"), "stremio of a");
  assert.equal(localStorage.getItem("harbor.profiles.v1"), "of a");
  assert.equal(saved()["harbor.parked-secrets.v1.a"], undefined);
  assert.equal(JSON.parse(saved()[auth.SESSION_KEY]).token, "token-a");
  assert.equal(saved()["harbor.theme-session.arriving"], undefined);
});

test("a store that cannot be written stops the change before anything is cleared", async () => {
  refuses = true;
  signIn("b");
  assert.equal(await changeHands(), false);
  assert.equal(takeChangeFailed(), true);
  assert.equal(localStorage.getItem("harbor.profiles.v1"), "of a");
  assert.equal(localStorage.getItem("harbor.auth.p1"), "stremio of a");
  refuses = false;
  await flushSecrets();
});

const HERE = "harbor.account.erased.react";
const THERE = "harbor.account.erased.swift";

test("a deletion is left for the Swift edition only where that one has been", async () => {
  signIn("a");
  await changeHands();
  auth.forgetDeletedAccount();
  await changeHands();
  assert.equal(saved()[THERE], undefined);

  setSecret(THERE, "[]");
  signIn("c");
  auth.forgetDeletedAccount();
  await flushSecrets();
  assert.equal(saved()[THERE], '["c"]');
  await changeHands();
  assert.equal(saved()[THERE], '["c"]', "it outlives the clearing");
  setSecret(THERE, null);
});

test("an account deleted in the Swift edition is cleared here, wherever its things are", async () => {
  signIn("a");
  await changeHands();
  localStorage.setItem("harbor.profiles.v1", "of a");
  localStorage.setItem("harbor.auth.p1", "stremio of a");
  setSecret("harbor.vault-key.v2.a", "key");
  setSecret(HERE, '["a"]');
  assert.equal(await changeHands(), true);
  assert.equal(auth.currentAuthor(), null);
  assert.equal(localStorage.getItem("harbor.profiles.v1"), null);
  assert.equal(/stremio of a|token-a|"key"/.test(disk.secrets), false, disk.secrets);
  assert.equal(saved()[HERE], undefined);
  assert.equal(await changeHands(), false);

  // Put away, with somebody else signed in.
  signIn("a");
  await changeHands();
  localStorage.setItem("harbor.auth.p1", "stremio of a");
  signIn("d");
  await changeHands();
  localStorage.setItem("harbor.profiles.v1", "of d");
  assert.equal(rows.has("a"), true);
  setSecret(HERE, '["a"]');
  assert.equal(await changeHands(), false);
  assert.equal(auth.currentAuthor()?.id, "d");
  assert.equal(localStorage.getItem("harbor.profiles.v1"), "of d");
  assert.equal(rows.has("a"), false);
  assert.equal(/stremio of a/.test(disk.secrets), false);
  assert.equal(localStorage.getItem("harbor.account.away")?.includes('"a"') ?? false, false);
});
