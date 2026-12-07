import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

// API keys per profile: a profile other than the primary uses the primary's key or its own,
// and typing its own never changes the primary's (linked profiles share its settings).

function fixture(opts: { sources?: Record<string, "primary" | "own">; linked?: boolean } = {}) {
  const secrets = new Map<string, string>();
  const blobs: Record<string, Record<string, unknown>> = {
    shared: { tmdbKey: "tmdb-main", rdKey: "rd-main", theme: "dark" },
    kid: { tmdbKey: "tmdb-kid-old", rdKey: "rd-main", theme: "dark" },
  };
  const roster = [
    { id: "me", isPrimary: true, settingsLinked: true },
    { id: "kid", isPrimary: false, settingsLinked: opts.linked ?? true },
  ];
  let ownCheck: (profileId: string, item: string, primaryId: string) => boolean = () => false;
  const mocks: Record<string, unknown> = {
    "@/lib/secret-store": {
      getSecret: (k: string) => secrets.get(k) ?? null,
      setSecret: (k: string, v: string | null) =>
        v == null ? secrets.delete(k) : secrets.set(k, v),
    },
    "@/lib/settings/profile-store": {
      MIRROR_KEY: "harbor.settings",
      loadEffective: (id: string, linked: boolean) => ({ ...(linked ? blobs.shared : blobs[id]) }),
    },
    "@/lib/settings/secret-fields": {
      SECRET_SETTING_FIELDS: [],
      readSettingsSecrets: (k: string) => JSON.parse(secrets.get(`mirror:${k}`) ?? "null"),
      writeSettingsSecrets: (k: string, v: unknown) =>
        secrets.set(`mirror:${k}`, JSON.stringify(v)),
    },
    "./account-signins": {
      primaryProfileId: () => "me",
      registerCredentialItems: (_: unknown, check: typeof ownCheck) => (ownCheck = check),
      sourceOf: (profileId: string, item: string) =>
        profileId === "me" ? "own" : (opts.sources?.[item] ?? "primary"),
    },
    "./roster-store": { readLocalRoster: () => roster },
  };
  const output = ts.transpileModule(readFileSync("src/lib/profile-sync/profile-keys.ts", "utf8"), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const api: any = {};
  new Function("require", "exports", output)((name: string) => {
    assert.ok(name in mocks, `Unexpected dependency ${name}`);
    return mocks[name];
  }, api);
  return { api, secrets, blobs, ownCheck: (p: string, i: string) => ownCheck(p, i, "me") };
}

test("the primary's settings come back as they are", () => {
  const f = fixture();
  const s = { tmdbKey: "tmdb-main" };
  assert.equal(f.api.resolveKeys(s, "me"), s);
});

test("another profile reads each key from the primary or its own", () => {
  const f = fixture({ sources: { rdKey: "own" } });
  f.api.writeOwnKey("kid", "rdKey", "rd-kid");
  const s = f.api.resolveKeys(f.blobs.shared, "kid");
  assert.equal(s.tmdbKey, "tmdb-main");
  assert.equal(s.rdKey, "rd-kid");
  assert.equal(s.theme, "dark");
});

test("a key of its own it hasn't typed yet is empty, not the primary's", () => {
  const f = fixture({ sources: { tmdbKey: "own" } });
  assert.equal(f.api.resolveKeys(f.blobs.shared, "kid").tmdbKey, "");
});

test("typing a key never reaches the shared settings", () => {
  const f = fixture({ sources: { rdKey: "own" } });
  const rest = f.api.routeKeyPatch({ rdKey: "rd-kid", tmdbKey: "typed", theme: "light" }, "kid");
  assert.deepEqual(rest, { theme: "light" });
  assert.deepEqual(f.api.readOwnKeys("kid"), { rdKey: "rd-kid" });
  // The primary's own edits go to its settings as before.
  const mine = { tmdbKey: "new-main" };
  assert.equal(f.api.routeKeyPatch(mine, "me"), mine);
});

test("an older profile with settings of its own keeps a key that differs from the primary's", () => {
  const f = fixture({ linked: false });
  assert.equal(f.ownCheck("kid", "tmdbKey"), true);
  assert.deepEqual(f.api.readOwnKeys("kid"), { tmdbKey: "tmdb-kid-old" });
  // The same key as the primary's isn't one of its own.
  assert.equal(f.ownCheck("kid", "rdKey"), false);
});

test("a linked older profile has none of its own", () => {
  const f = fixture();
  assert.equal(f.ownCheck("kid", "tmdbKey"), false);
});

test("the copy other code reads gets the keys the active profile uses", () => {
  const f = fixture({ sources: { rdKey: "own" } });
  f.api.writeOwnKey("kid", "rdKey", "rd-kid");
  f.api.mirrorResolvedKeys(f.api.resolveKeys(f.blobs.shared, "kid"), "kid");
  const mirror = JSON.parse(f.secrets.get("mirror:harbor.settings")!);
  assert.equal(mirror.fields.rdKey, "rd-kid");
  assert.equal(mirror.fields.tmdbKey, "tmdb-main");
});
