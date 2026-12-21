// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";
import * as sharedLogin from "../src/lib/shared-login.ts";

type Cw = typeof import("../src/lib/cw-profile.ts");
type Progress = typeof import("../src/lib/signed-out-progress.ts");
type LocalCw = typeof import("../src/lib/local-cw.ts");

/** Mum holds the login, Dad uses it, Carol has one of her own; nobody is signed in. */
const PROFILES = [
  { id: "mum", isPrimary: true },
  { id: "dad", shareStremioWith: "mum" },
  { id: "carol", shareStremioWith: null },
];
const CW = "harbor.localcw.v1.";
const OWN_CW = "harbor.localcw.private.v1.";
const OWN_RESUME = "harbor.resume.private.v1.";
const OWN_DISMISSED = "harbor.cw.dismissed.private.v1.";

function home(stored: Record<string, unknown>, separate = false) {
  const data = new Map<string, string>();
  const storage = {
    get length() {
      return data.size;
    },
    key: (i: number) => [...data.keys()][i] ?? null,
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, v),
    removeItem: (k: string) => void data.delete(k),
  };
  const put = (key: string, value: unknown) => data.set(key, JSON.stringify(value));
  put("harbor.profiles.v1", { activeId: "mum", profiles: PROFILES });
  put("harbor.settings.shared", { libraryPerProfile: separate, _libraryPerProfileV1: true });
  for (const [key, value] of Object.entries(stored)) put(key, value);
  const load = <T>(path: string, mocks: Record<string, unknown>): T => {
    const output = ts.transpileModule(readFileSync(new URL(path, import.meta.url), "utf8"), {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
    }).outputText;
    const exports = {};
    new Function("require", "exports", "localStorage", "window", output)(
      (name: string) => {
        assert.ok(name in mocks, `Unexpected dependency: ${name}`);
        return mocks[name];
      },
      exports,
      storage,
      undefined,
    );
    return exports as T;
  };
  const cw = load<Cw>("../src/lib/cw-profile.ts", {});
  const progress = load<Progress>("../src/lib/signed-out-progress.ts", {
    "./cw-profile": cw,
    "./shared-login": sharedLogin,
    "./storage-recovery": {
      setItemWithRecovery: (k: string, v: string) => (storage.setItem(k, v), true),
    },
  });
  const localCw = () =>
    load<LocalCw>("../src/lib/local-cw.ts", {
      "./cw-profile": cw,
      "./active-profile-id": { isNuvioProviderActive: () => false, getNuvioActiveSlot: () => 1 },
      "./watched-threshold": { watchedThresholdForId: () => 92 },
    });
  const json = (key: string) => JSON.parse(data.get(key) ?? "null");
  return { data, put, json, cw, progress, localCw };
}

const at = (t: number, more: object = {}) => ({ id: "x", type: "movie", name: "x", t, ...more });

test("without a login each profile has its own progress, even one that shares with nobody", () => {
  const h = home({});
  for (const id of ["mum", "dad", "carol"]) {
    assert.equal(h.cw.cwProfileScope(id).private, true, id);
    assert.deepEqual(h.cw.resumeStore(id), { own: id, apart: false });
    assert.equal(h.cw.keepsProgressApart(id), false, "its trackers go on showing");
  }
  assert.deepEqual(h.cw.profileLogin("dad"), { profileId: "dad", holderId: "mum", authKey: null });
  assert.equal(h.cw.withoutStremioLogin("nobody"), false, "only profiles on the roster");
  h.put("harbor.auth.mum", { authKey: "k" });
  assert.equal(h.cw.cwProfileScope("dad").private, false, "Mum's login is his");
  assert.equal(h.cw.withoutStremioLogin("carol"), true);
  h.data.set("harbor.account-provider", "nuvio");
  assert.equal(h.cw.withoutStremioLogin("carol"), false);
});

test("asked for the shared list, a profile without a login answers its own", () => {
  const h = home({ [`${CW}mum`]: { tt9: at(1, { id: "tt9" }) } });
  const cw = h.localCw();
  cw.saveLocalCw({ ...at(5), id: "kitsu:1", positionMs: 1, durationMs: 9 } as never, "dad");
  assert.deepEqual(Object.keys(h.json(`${OWN_CW}dad`)), ["kitsu:1"]);
  assert.deepEqual(Object.keys(h.json(`${CW}mum`)), ["tt9"]);
  assert.deepEqual(cw.listLocalCw(false, "mum"), []);
  cw.clearAllLocalCw("dad");
  assert.deepEqual(h.json(`${CW}mum`), {}, "a sign-out still clears the login's list");
});

test("what the shared lists held moves to the profile holding the login, once, newest first", () => {
  const h = home({
    [`${CW}mum`]: { tt1: at(100), tt2: at(200), tt3: at(300), n: at(1, { external: "nuvio" }) },
    [`${OWN_CW}mum`]: { tt1: at(150), tt4: at(50) },
    // Taken out of her own list since: the copy in the shared one is stale.
    "harbor.sync.shadow.cw.mum": { seen: { tt3: 300 }, gone: {} },
    [`${CW}carol`]: { tt5: at(10) },
    "harbor.resume": { tt1: { ms: 1, t: 100 }, tt2: { ms: 2, t: 200 } },
    [`${OWN_RESUME}mum`]: { tt1: { ms: 9, t: 150 } },
    "harbor.cw.dismissed.v1": { tt7: 70 },
    [`${OWN_DISMISSED}dad`]: { tt7: { t: 90, v: "x" } },
  });
  h.progress.moveSignedOutProgress(PROFILES);
  assert.deepEqual(h.json(`${OWN_CW}mum`), { tt1: at(150), tt2: at(200), tt4: at(50) });
  assert.deepEqual(h.json(`${OWN_CW}carol`), { tt5: at(10) });
  assert.equal(h.data.has(`${OWN_CW}dad`), false, "Dad gets none of Mum's");
  assert.deepEqual(h.json(`${OWN_RESUME}mum`), { tt1: { ms: 9, t: 150 }, tt2: { ms: 2, t: 200 } });
  assert.equal(h.data.has(`${OWN_RESUME}dad`), false);
  assert.equal(h.data.has(`${CW}mum`) || h.data.has("harbor.resume"), false);
  assert.deepEqual(h.json(`${OWN_DISMISSED}mum`), { tt7: 70 });
  assert.deepEqual(h.json(`${OWN_DISMISSED}dad`), { tt7: { t: 90, v: "x" } });

  h.put(`${CW}mum`, { tt8: at(800) });
  h.progress.moveSignedOutProgress(PROFILES);
  assert.equal(h.json(`${OWN_CW}mum`).tt8, undefined, "only once");
});

test("a profile with a login keeps its shared lists where they are", () => {
  const h = home({
    "harbor.auth.mum": { authKey: "k" },
    [`${CW}mum`]: { tt1: at(100) },
    "harbor.resume": { tt1: { ms: 1, t: 100 } },
  });
  h.progress.moveSignedOutProgress(PROFILES);
  assert.deepEqual(h.json(`${CW}mum`), { tt1: at(100) });
  assert.equal(h.data.has("harbor.resume"), true);
  assert.equal(h.data.has(`${OWN_CW}mum`), false);
});

test("at a sign-in a profile's progress joins the login's lists, and stays its own if apart", () => {
  const kept = {
    [`${OWN_CW}mum`]: { "kitsu:1": at(100), tt2: at(200) },
    [`${OWN_CW}dad`]: { "kitsu:2": at(100) },
    [`${OWN_RESUME}mum`]: { tt2: { ms: 2, t: 200 }, tt3: { ms: 3, t: 10 } },
    "harbor.resume": { tt3: { ms: 30, t: 100 } },
    [`${OWN_DISMISSED}mum`]: { tt7: 70 },
    "harbor.auth.mum": { authKey: "k" },
  };
  const h = home(kept, true);
  h.progress.joinLoginProgress("mum");
  h.progress.joinLoginProgress("dad");
  assert.deepEqual(h.json(`${CW}mum`), { "kitsu:1": at(100) }, "Stremio's titles go to its cloud");
  assert.deepEqual(h.json("harbor.resume"), { tt2: { ms: 2, t: 200 }, tt3: { ms: 30, t: 100 } });
  assert.deepEqual(h.json("harbor.cw.dismissed.v1"), { tt7: 70 });
  assert.ok(h.json(`${OWN_CW}mum`).tt2, "nothing it kept is taken away");
});
