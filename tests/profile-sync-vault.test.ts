// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";

type Crypto = typeof import("../src/lib/profile-sync/vault-crypto.ts");
type Section = typeof import("../src/lib/layout-sync/vault-section.ts");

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

function memory() {
  const data = new Map<string, string>();
  return {
    data,
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, String(v)),
    removeItem: (k: string) => void data.delete(k),
  };
}

function loadCrypto() {
  const secrets = new Map<string, string>();
  const mod = load<Crypto>(
    "../src/lib/profile-sync/vault-crypto.ts",
    {
      "@/lib/secret-store": {
        getSecret: (k: string) => secrets.get(k) ?? null,
        setSecret: (k: string, v: string | null) =>
          v == null ? secrets.delete(k) : secrets.set(k, v),
      },
    },
    {},
  );
  return { mod, secrets };
}

test("a vault sealed on one device opens on another with the same password", async () => {
  const a = loadCrypto();
  const b = loadCrypto();
  await a.mod.rememberVaultKey("correct horse", "acct-1");
  await b.mod.rememberVaultKey("correct horse", "acct-1");
  const sealed = await a.mod.sealVault((await a.mod.vaultKeyFor("acct-1"))!, { stremio: 1 });
  assert.ok(a.mod.isSealedVault(sealed));
  assert.equal(JSON.stringify(sealed).includes("stremio"), false, "nothing readable on the wire");
  assert.deepEqual(await b.mod.openVault((await b.mod.vaultKeyFor("acct-1"))!, sealed), {
    stremio: 1,
  });
});

test("another password or a tampered vault opens to nothing", async () => {
  const a = loadCrypto();
  await a.mod.rememberVaultKey("old password", "acct-1");
  const sealed = await a.mod.sealVault((await a.mod.vaultKeyFor("acct-1"))!, { x: 1 });
  const b = loadCrypto();
  await b.mod.rememberVaultKey("new password", "acct-1");
  assert.equal(await b.mod.openVault((await b.mod.vaultKeyFor("acct-1"))!, sealed), null);
  const flipped = { ...sealed, ct: (sealed.ct[0] === "A" ? "B" : "A") + sealed.ct.slice(1) };
  assert.equal(await a.mod.openVault((await a.mod.vaultKeyFor("acct-1"))!, flipped), null);
});

test("no key until the password has been typed on this device", async () => {
  const a = loadCrypto();
  assert.equal(a.mod.hasVaultKey("acct-1"), false);
  assert.equal(await a.mod.vaultKeyFor("acct-1"), null);
});

function loadSection(opts: { roster: Array<{ id: string; shareStremioWith?: string | null }> }) {
  const storage = memory();
  const settings = new Map<string, Record<string, unknown>>();
  const events: string[] = [];
  const mod = load<Section>(
    "../src/lib/layout-sync/vault-section.ts",
    {
      "@/lib/profile-sync/scheduler": { markSectionDirty: () => {} },
      "@/lib/profile-sync/roster-store": { readLocalRoster: () => opts.roster },
      "@/lib/profile-sync/vault-crypto": {},
      "@/lib/settings/defaults": { DEFAULT: { rdKey: "", customJs: "", theme: "dark" } },
      "@/lib/theme-auth": { currentAuthor: () => null, subscribeAuthor: () => () => {} },
      "./settings-fields": {
        SEALED_SETTING_FIELDS: ["rdKey", "customJs"],
        pickKnownSettings: (v: Record<string, unknown> | undefined, d: object, allow: (f: string) => boolean) =>
          Object.fromEntries(
            Object.entries(v ?? {}).filter(([f]) => Object.hasOwn(d, f) && allow(f)),
          ),
      },
      "./store": {
        readSettingsFor: (id: string) => settings.get(id) ?? null,
        writeSettingsFor: (id: string, patch: Record<string, unknown>) => {
          settings.set(id, { ...settings.get(id), ...patch });
          return true;
        },
      },
    },
    {
      localStorage: storage,
      window: { dispatchEvent: (e: { type: string }) => events.push(e.type) },
      CustomEvent: class {
        type: string;
        constructor(type: string) {
          this.type = type;
        }
      },
    },
  );
  return { mod, storage, settings, events };
}

const session = { authKey: "stremio-key", user: { _id: "u1", email: "me@example.invalid" } };

test("the payload carries the profile's own Stremio sign-in and the keys it holds", () => {
  const h = loadSection({ roster: [{ id: "me" }] });
  h.storage.setItem("harbor.auth.me", JSON.stringify(session));
  h.settings.set("me", { rdKey: "rd-123", customJs: "", theme: "dark" });
  assert.deepEqual(h.mod.buildVaultPayload("me"), {
    stremio: session,
    settings: { rdKey: "rd-123" },
  });
});

test("a new device adopts the sign-in and keys it does not have", () => {
  const h = loadSection({ roster: [{ id: "fresh" }] });
  h.settings.set("fresh", { rdKey: "", customJs: "", theme: "dark" });
  h.mod.applyVaultPayload("fresh", { stremio: session, settings: { rdKey: "rd-123" } });
  assert.deepEqual(JSON.parse(h.storage.getItem("harbor.auth.fresh")!), session);
  assert.equal(h.settings.get("fresh")?.rdKey, "rd-123");
  assert.ok(h.events.includes("harbor:stremio-session-adopted"));
});

test("what this device already has is never replaced", () => {
  const h = loadSection({ roster: [{ id: "me" }] });
  const mine = { authKey: "mine", user: { _id: "u2" } };
  h.storage.setItem("harbor.auth.me", JSON.stringify(mine));
  h.settings.set("me", { rdKey: "typed-here", customJs: "", theme: "dark" });
  h.mod.applyVaultPayload("me", { stremio: session, settings: { rdKey: "rd-123" } });
  assert.deepEqual(JSON.parse(h.storage.getItem("harbor.auth.me")!), mine);
  assert.equal(h.settings.get("me")?.rdKey, "typed-here");
});

test("a profile that shares another's Stremio login gets no session of its own", () => {
  const h = loadSection({ roster: [{ id: "kid", shareStremioWith: "me" }] });
  h.settings.set("kid", {});
  h.mod.applyVaultPayload("kid", { stremio: session });
  assert.equal(h.storage.getItem("harbor.auth.kid"), null);
});
