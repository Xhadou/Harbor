// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import ts from "typescript";
import * as sharedLogin from "../src/lib/shared-login.ts";

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

const SHARED = "harbor.resume";
const PRIVATE = (id: string) => `harbor.resume.private.v1.${id}`;

// Run the real resume module with isolated storage and a chosen private-profile scope.
function harness(privateProfileId: string | null, stored: Record<string, unknown> = {}) {
  // `bob` and `alice` share the primary's login; `carol` signed in to Stremio herself.
  const roster = {
    activeId: privateProfileId ?? "primary",
    profiles: [
      { id: "primary", isPrimary: true },
      { id: "alice", shareStremioWith: "primary" },
      { id: "bob", shareStremioWith: "primary" },
      { id: "carol", shareStremioWith: null },
    ],
  };
  const logins = {
    "harbor.auth.primary": { authKey: "key-primary" },
    "harbor.auth.carol": { authKey: "key-carol" },
  };
  const data = new Map<string, string>(
    Object.entries({ "harbor.profiles.v1": roster, ...logins, ...stored }).map(([k, v]) => [
      k,
      JSON.stringify(v),
    ]),
  );
  let failingKey: string | null = null;
  const storage = {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => {
      if (k === failingKey) throw new Error("Fixture storage unavailable");
      data.set(k, v);
    },
    removeItem: (k: string) => data.delete(k),
  };
  const load = (path: string, mocks: Record<string, unknown>) => {
    const output = ts.transpileModule(read(path), {
      compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
    }).outputText;
    const module = { exports: {} };
    new Function("require", "module", "exports", "localStorage", output)(
      (name: string) => {
        assert.ok(Object.hasOwn(mocks, name), `Unexpected dependency: ${name}`);
        return mocks[name];
      },
      module,
      module.exports,
      storage,
    );
    return module.exports;
  };
  const api = load("src/lib/resume.ts", {
    "./cw-profile": load("src/lib/cw-profile.ts", {}),
    "./shared-login": sharedLogin,
    "./active-profile-id": { isNuvioProviderActive: () => false, getNuvioActiveSlot: () => 1 },
  });
  return {
    api: api as typeof import("../src/lib/resume"),
    roster: roster.profiles.map((p) => ({ id: p.id, isPrimary: p.id === "primary" })),
    data,
    failWritesTo: (key: string) => {
      failingKey = key;
    },
  };
}

const keysIn = (data: Map<string, string>, key: string) =>
  Object.keys(JSON.parse(data.get(key) ?? "{}"));

test("local playback that passes its owner is readable under a private profile", () => {
  const { api, data } = harness("alice");
  api.saveResumeMs("tt1", 90_000, 1, 4, undefined, undefined, undefined, "alice");
  // Only its own list: the shared one is the primary's, whose position this must not move.
  assert.equal(data.has(SHARED), false);
  assert.deepEqual(keysIn(data, PRIVATE("alice")), ["tt1|s1e4"]);
  assert.equal(api.readResumeMs("tt1", 1, 4), 90_000);
});

test("a local write that omits its owner is invisible to a private profile", () => {
  const { api, data } = harness("alice");
  api.saveResumeMs("tt1", 90_000, 1, 4);
  // This is the shape that broke player exit: written shared, read private.
  assert.deepEqual(keysIn(data, SHARED), ["tt1|s1e4"]);
  assert.equal(data.has(PRIVATE("alice")), false);
  assert.equal(api.readResumeMs("tt1", 1, 4), 0);
});

test("without a private profile the owner-less write is readable", () => {
  const { api } = harness(null);
  api.saveResumeMs("tt1", 90_000, 1, 4);
  assert.equal(api.readResumeMs("tt1", 1, 4), 90_000);
});

test("imported progress stays shared and never claims private ownership", () => {
  const { api, data } = harness("alice");
  api.saveResumeBatch([{ id: "tt2", ms: 1_000, season: 1, episode: 1 }]);
  assert.deepEqual(keysIn(data, SHARED), ["tt2|s1e1"]);
  assert.equal(data.has(PRIVATE("alice")), false);
});

test("a profile clearing a title leaves the primary's position alone", () => {
  const { api, data } = harness("alice");
  api.saveResumeMs("tt1", 60_000, 1, 4, undefined, undefined, undefined, "primary");
  api.saveResumeMs("tt1", 90_000, 1, 4, undefined, undefined, undefined, "alice");
  api.clearResume("tt1", 1, 4, "alice");
  assert.deepEqual(keysIn(data, SHARED), ["tt1|s1e4"]);
  assert.deepEqual(keysIn(data, PRIVATE("alice")), []);
  assert.equal(api.readResumeMs("tt1", 1, 4), 0);
});

test("lastPlayedEpisode reads the same scope the owner write populated", () => {
  const { api } = harness("alice");
  api.saveResumeMs("tt1", 20_000, 1, 2, undefined, undefined, undefined, "alice");
  const last = api.lastPlayedEpisode("tt1");
  assert.equal(last?.season, 1);
  assert.equal(last?.episode, 2);
  assert.equal(last?.ms, 20_000);
});

test("lastPlayedEpisode finds nothing when the write skipped the private scope", () => {
  const { api } = harness("alice");
  api.saveResumeMs("tt1", 20_000, 1, 2);
  assert.equal(api.lastPlayedEpisode("tt1"), null);
});

test("an acknowledged context action clears only the active private resume scope", () => {
  const { api, data } = harness("alice");
  api.saveResumeMs("tt1", 90_000, 1, 4, undefined, undefined, undefined, "alice");
  api.saveResumeMs("tt1", 60_000, 1, 4, undefined, undefined, undefined, "bob");
  api.clearResume("tt1", 1, 4, { acknowledged: true });
  assert.deepEqual(keysIn(data, PRIVATE("alice")), []);
  assert.deepEqual(keysIn(data, PRIVATE("bob")), ["tt1|s1e4"]);
  assert.equal(data.has(SHARED), false);
});

test("failed acknowledged private removal reports failure and invalidates the mutated cache", () => {
  const h = harness("alice");
  h.api.saveResumeMs("tt1", 90_000, 1, 4, undefined, undefined, undefined, "alice");
  assert.equal(h.api.readResumeMs("tt1", 1, 4), 90_000);
  h.failWritesTo(PRIVATE("alice"));
  assert.throws(
    () => h.api.clearResume("tt1", 1, 4, { acknowledged: true }),
    /Fixture storage unavailable/,
  );
  assert.equal(h.api.readResumeMs("tt1", 1, 4), 90_000);
});

test("the primary keeps its own position whatever the others watch", () => {
  const { api } = harness(null);
  api.saveResumeMs(
    "tt1",
    101_000,
    undefined,
    undefined,
    undefined,
    undefined,
    undefined,
    "primary",
  );
  for (const other of ["alice", "carol"])
    api.saveResumeMs("tt1", 10_000, undefined, undefined, undefined, undefined, undefined, other);
  assert.equal(api.readResumeMs("tt1"), 101_000);
});

test("a profile with a Stremio login of its own reads and writes only its own list", () => {
  const { api, data } = harness("carol", { [SHARED]: { tt1: { ms: 101_000, t: 5 } } });
  assert.equal(api.readResumeMs("tt1"), 0);
  api.saveResumeBatch([{ id: "tt2", ms: 1_000 }]);
  api.saveResumeMs("tt3", 2_000, undefined, undefined, undefined, undefined, "trakt");
  assert.deepEqual(keysIn(data, SHARED), ["tt1"]);
  assert.deepEqual(keysIn(data, PRIVATE("carol")), ["tt2", "tt3"]);
  assert.equal(api.readResumeMs("tt2"), 1_000);
});

test("a tracker's positions under a sharing profile don't reach the primary's list", () => {
  const { api, data } = harness("alice");
  api.saveResumeMs("tt1", 1_000, undefined, undefined, undefined, undefined, "trakt");
  api.saveResumeBatch([{ id: "tt2", ms: 1_000, source: "simkl" }]);
  assert.equal(data.has(SHARED), false);
});

test("signing one profile out of Stremio leaves the primary's positions", () => {
  const { api, data } = harness("carol", { [SHARED]: { tt1: { ms: 101_000, t: 5 } } });
  api.clearAllResumeForProfile("carol");
  assert.deepEqual(keysIn(data, SHARED), ["tt1"]);
  api.clearAllResumeForProfile("primary");
  assert.equal(data.has(SHARED), false);
});

test("positions that leaked into the primary's list are taken back out, once", () => {
  const { api, data, roster } = harness(null, {
    [SHARED]: {
      tt1: { ms: 10_677, t: 60 },
      tt2: { ms: 20_000, t: 70 },
      tt3: { ms: 30_000, t: 80 },
      tt4: { ms: 40_000, t: 95 },
    },
    [PRIVATE("primary")]: { tt1: { ms: 101_518, t: 40 }, tt3: { ms: 30_000, t: 80 } },
    [PRIVATE("alice")]: { tt1: { ms: 10_677, t: 60 }, tt4: { ms: 41_000, t: 90 } },
    [PRIVATE("carol")]: { tt2: { ms: 20_000, t: 70 } },
  });
  api.unmixSharedResume(roster);
  assert.equal(api.readResumeMs("tt1"), 101_518);
  assert.equal(api.readResumeMs("tt2"), 0);
  assert.equal(api.readResumeMs("tt3"), 30_000);
  assert.equal(api.readResumeMs("tt4"), 40_000);
  const after = data.get(SHARED);
  data.set(PRIVATE("alice"), JSON.stringify({ tt3: { ms: 30_000, t: 80 } }));
  api.unmixSharedResume(roster);
  assert.equal(data.get(SHARED), after);
});

test("the shared list stays with its login when another profile becomes the primary", () => {
  const { api, data } = harness("carol", {
    [SHARED]: { tt1: { ms: 10_000, t: 1 } },
    [PRIVATE("carol")]: { tt1: { ms: 20_000, t: 2 } },
  });
  const roster = JSON.parse(data.get("harbor.profiles.v1")!);
  api.claimSharedResume(roster.profiles);
  for (const p of roster.profiles) p.isPrimary = p.id === "carol";
  data.set("harbor.profiles.v1", JSON.stringify(roster));
  assert.equal(api.readResumeMs("tt1"), 20_000, "Carol's own, not the list of the old primary");
  data.set("harbor.profiles.v1", JSON.stringify({ ...roster, activeId: "primary" }));
  assert.equal(api.readResumeMs("tt1"), 10_000);
});

test("whoever takes over a login takes its positions, and keeps their own", () => {
  const { api, data } = harness("bob", {
    [SHARED]: { tt1: { ms: 10_000, t: 9 }, tt2: { ms: 5_000, t: 1 } },
    [PRIVATE("bob")]: { tt1: { ms: 20_000, t: 2 } },
  });
  const roster = JSON.parse(data.get("harbor.profiles.v1")!);
  api.claimSharedResume(roster.profiles);
  api.inheritResume("primary", "bob");
  const profiles = [
    { id: "bob", isPrimary: true },
    { id: "alice", shareStremioWith: "bob" },
  ];
  data.set("harbor.profiles.v1", JSON.stringify({ activeId: "bob", profiles }));
  data.set("harbor.auth.bob", data.get("harbor.auth.primary")!);
  assert.equal(api.readResumeMs("tt1"), 20_000);
  assert.equal(api.readResumeMs("tt2"), 5_000);
});

test("a profile without a Stremio login reads and writes only its own list", () => {
  const { api, data } = harness("alice", { "harbor.auth.primary": null });
  data.set(
    "harbor.settings.shared",
    JSON.stringify({ libraryPerProfile: false, _libraryPerProfileV1: true }),
  );
  api.saveResumeMs("tt1", 1_000, undefined, undefined, undefined, undefined, undefined, "alice");
  api.saveResumeMs("tt2", 2_000, undefined, undefined, undefined, undefined, "trakt");
  assert.deepEqual(keysIn(data, PRIVATE("alice")), ["tt1", "tt2"]);
  assert.equal(data.has(SHARED), false);
  assert.equal(api.readResumeMs("tt1"), 1_000);
});
