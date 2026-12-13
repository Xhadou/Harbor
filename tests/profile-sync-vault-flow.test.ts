// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";

type Keys = typeof import("../src/lib/profile-sync/vault-keys.ts");

function compile(path: string) {
  return ts.transpileModule(readFileSync(new URL(path, import.meta.url), "utf8"), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
}

/** One device: its own storage and secret store, signed in to account "acct". */
function device() {
  const data = new Map<string, string>();
  const storage = {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, v),
    removeItem: (k: string) => void data.delete(k),
  };
  const secrets = new Map<string, string>();
  const dirty: string[] = [];
  const requireIn = (mocks: Record<string, unknown>) => (name: string) => {
    assert.ok(name in mocks, `Unexpected dependency: ${name}`);
    return mocks[name];
  };
  const cryptoModule = { exports: {} };
  new Function("require", "module", "exports", compile("../src/lib/profile-sync/vault-crypto.ts"))(
    requireIn({
      "@/lib/secret-store": {
        getSecret: (k: string) => secrets.get(k) ?? null,
        setSecret: (k: string, v: string | null) =>
          v == null ? secrets.delete(k) : secrets.set(k, v),
      },
    }),
    cryptoModule,
    cryptoModule.exports,
  );
  const module = { exports: {} };
  new Function(
    "require",
    "module",
    "exports",
    "localStorage",
    compile("../src/lib/profile-sync/vault-keys.ts"),
  )(
    requireIn({
      "@/lib/theme-auth": { currentAuthor: () => ({ id: "acct" }) },
      "@/lib/storage-recovery": {
        setItemWithRecovery: (k: string, v: string) => storage.setItem(k, v),
      },
      "./keys": {
        readJson: (k: string, fallback: unknown) => {
          const raw = storage.getItem(k);
          return raw ? JSON.parse(raw) : fallback;
        },
      },
      "./scheduler": { markSectionDirty: (s: string) => dirty.push(s), requestSyncPull: () => {} },
      "./vault-crypto": cryptoModule.exports,
    }),
    module,
    module.exports,
    storage,
  );
  return { keys: module.exports as Keys, secrets, dirty };
}

/** What the sync engine does: carry one device's account sections to another. */
function sync(from: ReturnType<typeof device>, to: ReturnType<typeof device>) {
  const keys = from.keys.vaultKeysSection.read("");
  if (keys) to.keys.vaultKeysSection.write("", keys);
  const link = from.keys.vaultLinkSection.read("");
  if (link) {
    const merged = to.keys.vaultLinkSection.merge!(to.keys.vaultLinkSection.read(""), link);
    to.keys.vaultLinkSection.write("", merged);
  }
}

test("first device sets up; a new device is locked until linked", async () => {
  const mac = device();
  const air = device();
  assert.equal(await mac.keys.vaultState(), "off");
  const recovery = await mac.keys.setUpVault();
  assert.equal(recovery.length, 24);
  assert.equal(await mac.keys.vaultState(), "ready");
  assert.ok(mac.dirty.includes("vaultkeys"));

  sync(mac, air);
  assert.equal(await air.keys.vaultState(), "locked");
  await assert.rejects(air.keys.setUpVault(), /already has a key/);

  const code = await air.keys.requestLink("MacBook Air");
  sync(air, mac);
  assert.equal(await mac.keys.approveLink("WRONGCODEWRONGCO"), null);
  assert.equal(await mac.keys.approveLink(code.toLowerCase()), "MacBook Air");
  sync(mac, air);
  assert.equal(await air.keys.checkLinkAnswer(), true);
  assert.equal(await air.keys.vaultState(), "ready");
  assert.deepEqual(await air.keys.usableVaultKey(), await mac.keys.usableVaultKey());
});

test("the recovery key unlocks a device when no other device is around", async () => {
  const mac = device();
  const recovery = await mac.keys.setUpVault();
  const fresh = device();
  sync(mac, fresh);
  assert.equal(await fresh.keys.unlockWithRecoveryKey("AAAAAAAAAAAAAAAAAAAAAAAA"), false);
  assert.equal(await fresh.keys.unlockWithRecoveryKey(recovery), true);
  assert.equal(await fresh.keys.vaultState(), "ready");
});

test("a new recovery key replaces the old one", async () => {
  const mac = device();
  const old = await mac.keys.setUpVault();
  const next = await mac.keys.replaceRecoveryKey();
  const fresh = device();
  sync(mac, fresh);
  assert.equal(await fresh.keys.unlockWithRecoveryKey(old), false);
  assert.equal(await fresh.keys.unlockWithRecoveryKey(next), true);
});

test("signing out forgets the key unless another profile here is still on the account", async () => {
  const mac = device();
  await mac.keys.setUpVault();
  mac.keys.forgetVaultKeyOnSignOut("acct", () => true);
  assert.equal(await mac.keys.vaultState(), "ready");
  mac.keys.forgetVaultKeyOnSignOut("acct", () => false);
  assert.equal(await mac.keys.vaultState(), "locked");
});

test("a key record the account does not have is dropped, so a new key can be made", async () => {
  const before = device();
  await before.keys.setUpVault();
  // The same record left behind on a device that moved to an account without one.
  const moved = device();
  sync(before, moved);
  assert.equal(await moved.keys.vaultState(), "locked");

  await moved.keys.vaultKeysSection.afterPull!(false);
  assert.equal(await moved.keys.vaultState(), "off");
  assert.equal((await moved.keys.setUpVault()).length, 24);
});

test("a device holding the key keeps its record when the server has none yet", async () => {
  const mac = device();
  await mac.keys.setUpVault();
  await mac.keys.vaultKeysSection.afterPull!(false);
  assert.notEqual(mac.keys.vaultKeysSection.read(""), null);
});

const passwordKey = (fill: number) => new Uint8Array(32).fill(fill);

test("turning on happens by itself at sign-in, and the same password unlocks another device", async () => {
  const mac = device();
  mac.keys.rememberPasswordKey("acct", passwordKey(1));
  await mac.keys.vaultKeysSection.afterPull!(false);
  assert.equal(await mac.keys.vaultState(), "ready");
  assert.ok(mac.dirty.includes("vaultkeys"));

  const air = device();
  air.keys.rememberPasswordKey("acct", passwordKey(1));
  sync(mac, air);
  await air.keys.vaultKeysSection.afterPull!(true);
  assert.equal(await air.keys.vaultState(), "ready");
  assert.deepEqual(await air.keys.usableVaultKey(), await mac.keys.usableVaultKey());
});

test("a different password does not unlock", async () => {
  const mac = device();
  mac.keys.rememberPasswordKey("acct", passwordKey(1));
  await mac.keys.vaultKeysSection.afterPull!(false);
  const other = device();
  other.keys.rememberPasswordKey("acct", passwordKey(2));
  sync(mac, other);
  await other.keys.vaultKeysSection.afterPull!(true);
  assert.equal(await other.keys.vaultState(), "locked");
});

test("a device with the key locks it to the password, and again after the password changes", async () => {
  const mac = device();
  const recovery = await mac.keys.setUpVault();
  mac.keys.rememberPasswordKey("acct", passwordKey(1));
  await mac.keys.vaultKeysSection.afterPull!(true);
  mac.keys.rememberPasswordKey("acct", passwordKey(2));
  await mac.keys.vaultKeysSection.afterPull!(true);

  const air = device();
  air.keys.rememberPasswordKey("acct", passwordKey(2));
  sync(mac, air);
  await air.keys.vaultKeysSection.afterPull!(true);
  assert.equal(await air.keys.vaultState(), "ready");
  // The recovery key still works beside it.
  const third = device();
  sync(mac, third);
  assert.equal(await third.keys.unlockWithRecoveryKey(recovery), true);
});

test("a record the server holds but this build cannot read is not replaced", async () => {
  const mac = device();
  mac.keys.rememberPasswordKey("acct", passwordKey(1));
  await mac.keys.vaultKeysSection.afterPull!(true);
  assert.equal(await mac.keys.vaultState(), "off");
  assert.equal(mac.dirty.length, 0);
});

test("signing out forgets what the password unlocks with", async () => {
  const mac = device();
  mac.keys.rememberPasswordKey("acct", passwordKey(1));
  mac.keys.forgetVaultKeyOnSignOut("acct", () => false);
  assert.equal(mac.secrets.size, 0);
});
