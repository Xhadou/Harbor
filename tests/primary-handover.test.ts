// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";

// "Set as primary" moves the role. The connections and keys each profile uses stay the ones
// it had: the old primary's move to the new one, and the old one takes them from there.

const TRAKT = "harbor.trakt.session.v1";
const SIMKL = "harbor.simkl.session.v1";

type Blob = Record<string, unknown>;

function household(opts: { dadLinked?: boolean; sources?: Record<string, "primary" | "own"> }) {
  const secrets = new Map<string, string>();
  const roster = [
    { id: "mum", isPrimary: true, settingsLinked: true, createdAt: 0 },
    { id: "dad", isPrimary: false, settingsLinked: opts.dadLinked ?? true, createdAt: 0 },
    { id: "kid", isPrimary: false, settingsLinked: true, createdAt: 0 },
  ];
  const store = new Map<string, string>([
    [
      "harbor.credential-sources.v1",
      JSON.stringify({
        dad: Object.fromEntries(
          Object.entries(opts.sources ?? {}).map(([k, v]) => [k, { t: 5, v }]),
        ),
      }),
    ],
  ]);
  const blobs: Record<string, Blob> = {
    shared: {
      tmdbKey: "tmdb-home",
      rdKey: "rd-home",
      secondaryPrivileges: { canAddProfiles: true },
    },
    dad: { tmdbKey: "", rdKey: "", theme: "dad's", secondaryPrivileges: { canAddProfiles: false } },
  };
  const key = (id: string, linked: boolean) => (linked ? "shared" : id);
  const localStorage = {
    getItem: (k: string) => store.get(k) ?? null,
    setItem: (k: string, v: string) => void store.set(k, v),
  };
  const mocks: Record<string, unknown> = {
    "@/lib/active-profile-id": { activeProfileId: () => "mum" },
    "@/lib/profile-sync/roster-store": { readLocalRoster: () => roster },
    "./roster-store": { readLocalRoster: () => roster },
    "@/lib/secret-store": {
      SECRETS_READY: "ready",
      getSecret: (k: string) => secrets.get(k) ?? null,
      setSecret: (k: string, v: string | null) =>
        v == null ? secrets.delete(k) : secrets.set(k, v),
      secretsLoaded: () => true,
      subscribeSecretChanges: () => () => {},
    },
    "@/lib/settings/profile-store": {
      MIRROR_KEY: "mirror",
      sourceKeyFor: key,
      loadEffective: (id: string, linked: boolean) => ({ ...blobs[key(id, linked)] }),
      storeBlobFor: (s: Blob, id: string, linked: boolean) => void (blobs[key(id, linked)] = s),
    },
    "@/lib/settings/secret-fields": {
      SECRET_SETTING_FIELDS: [],
      readSettingsSecrets: () => null,
      writeSettingsSecrets: () => {},
    },
    "@/lib/layout-sync/store": {
      writeSettingsFor: (id: string, patch: Blob) => {
        const at = key(id, roster.find((p) => p.id === id)!.settingsLinked);
        blobs[at] = { ...blobs[at], ...patch };
        return true;
      },
    },
  };
  const load = (path: string) => {
    const output = ts.transpileModule(readFileSync(new URL(path, import.meta.url), "utf8"), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
    }).outputText;
    const exports: any = {};
    new Function("require", "exports", "window", "localStorage", output)(
      (name: string) => {
        assert.ok(name in mocks, `Unexpected dependency ${name}`);
        return mocks[name];
      },
      exports,
      { addEventListener: () => {}, dispatchEvent: () => {} },
      localStorage,
    );
    return exports;
  };
  const signins = load("../src/lib/profile-sync/account-signins.ts");
  mocks["./account-signins"] = signins;
  const keys = load("../src/lib/profile-sync/profile-keys.ts");
  mocks["./profile-keys"] = keys;
  const { handOverPrimary } = load("../src/lib/profile-sync/primary-handover.ts");
  return {
    secrets,
    blobs,
    keys,
    signins,
    makeDadPrimary: () => {
      handOverPrimary("dad");
      for (const p of roster) p.isPrimary = p.id === "dad";
    },
    /** The key a profile ends up using. */
    keyOf: (id: string, field: string) => {
      const linked = roster.find((p) => p.id === id)!.settingsLinked;
      return keys.resolveKeys({ ...blobs[key(id, linked)] }, id)[field];
    },
    /** The connection a profile ends up using. */
    signinOf: (id: string, item: string) => {
      const from =
        signins.sourceOf(id, item) === "primary" ? roster.find((p) => p.isPrimary)!.id : id;
      return secrets.get(`${item}.${from}`) ?? null;
    },
  };
}

test("a connection the new primary borrowed moves to it, and everyone keeps using it", () => {
  const h = household({ sources: { [TRAKT]: "primary", [SIMKL]: "own" } });
  h.secrets.set(`${TRAKT}.mum`, "home-trakt");
  h.secrets.set(`${SIMKL}.mum`, "mum-simkl");
  h.secrets.set(`${SIMKL}.dad`, "dad-simkl");
  h.makeDadPrimary();
  for (const id of ["mum", "dad", "kid"]) assert.equal(h.signinOf(id, TRAKT), "home-trakt", id);
  assert.equal(h.secrets.has(`${TRAKT}.mum`), false, "one copy: a renewed token ends the other");
  assert.equal(h.signinOf("mum", SIMKL), "mum-simkl");
  assert.equal(h.signinOf("dad", SIMKL), "dad-simkl");
});

test("keys: the new primary's own one counts, the old primary keeps the one it had", () => {
  const h = household({ sources: { tmdbKey: "primary", rdKey: "own", omdbKey: "own" } });
  h.keys.writeOwnKey("dad", "rdKey", "rd-dad");
  h.makeDadPrimary();
  assert.equal(h.keyOf("dad", "rdKey"), "rd-dad");
  assert.equal(h.keyOf("mum", "rdKey"), "rd-home");
  for (const id of ["mum", "dad", "kid"]) assert.equal(h.keyOf(id, "tmdbKey"), "tmdb-home", id);
  assert.deepEqual(h.keys.readOwnKeys("dad"), {}, "the primary's keys live in its settings");
});

test("a key of its own the new primary never filled in stays the household's", () => {
  const h = household({ sources: { rdKey: "own" } });
  h.makeDadPrimary();
  for (const id of ["mum", "dad", "kid"]) assert.equal(h.keyOf(id, "rdKey"), "rd-home", id);
});

test("a new primary with settings of its own gets the keys and what others may do", () => {
  const h = household({ dadLinked: false, sources: { tmdbKey: "primary", rdKey: "primary" } });
  h.makeDadPrimary();
  assert.equal(h.keyOf("dad", "tmdbKey"), "tmdb-home");
  assert.equal(h.blobs.dad.theme, "dad's");
  assert.deepEqual(h.blobs.dad.secondaryPrivileges, { canAddProfiles: true });
  assert.equal(h.keyOf("kid", "rdKey"), "rd-home");
  assert.equal(h.keyOf("mum", "rdKey"), "rd-home");
});
