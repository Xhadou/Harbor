// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";
import type { LocalCwEntry } from "../src/lib/local-cw.ts";
import type { LibraryItem } from "../src/lib/stremio.ts";

type Handover = typeof import("../src/lib/login-handover.ts");

function load(stored: Record<string, string>, remote: Record<string, unknown> = {}) {
  const data = new Map(Object.entries(stored));
  const calls: string[] = [];
  const sent: LibraryItem[] = [];
  const mocks: Record<string, unknown> = {
    "./cw-profile": { withoutStremioLogin: (id: string) => !data.has(`harbor.auth.${id}`) },
    "./local-cw": {
      inheritLocalCw: (a: string, b: string) => calls.push(`cw ${a}>${b}`),
      listLocalCw: () => [],
    },
    "./resume": { inheritResume: (a: string, b: string) => calls.push(`resume ${a}>${b}`) },
    "./stremio": {
      libraryGetOneStrict: async (_: string, id: string) => {
        if (remote[id] === "unreachable") throw new Error("offline");
        return remote[id] ?? null;
      },
    },
    "./stremio-write-queue": {
      cloudLibraryPut: async (_: string, item: LibraryItem) => (sent.push(item), true),
    },
  };
  const output = ts.transpileModule(
    readFileSync(new URL("../src/lib/login-handover.ts", import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const exports = {} as Handover;
  new Function("require", "exports", "localStorage", output)((n: string) => mocks[n], exports, {
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, v),
  });
  return { api: exports, data, calls, sent };
}

const entry = (id: string, more: Partial<LocalCwEntry> = {}): LocalCwEntry => ({
  id,
  type: "movie",
  name: id,
  positionMs: 60_000,
  durationMs: 600_000,
  t: 1_000,
  ...more,
});

test("the heir gets the sign-in and what was kept for the login, and keeps its own marks", () => {
  const h = load({
    "harbor.auth.mum": "mum's",
    "harbor.auth.dad": "an old one",
    "harbor.installed-addons.mum": "addons",
    "harbor.moviewatched.v1.mum": "mum's films",
    "harbor.moviewatched.v1.dad": "dad's films",
  });
  h.api.inheritLogin("mum", "dad");
  assert.equal(h.data.get("harbor.auth.dad"), "mum's");
  assert.equal(h.data.get("harbor.installed-addons.dad"), "addons");
  assert.equal(h.data.get("harbor.moviewatched.v1.dad"), "dad's films");
  assert.deepEqual(h.calls, ["cw mum>dad", "resume mum>dad"]);
});

test("a sign-in that already came from the device that deleted the profile stays", () => {
  const h = load({ "harbor.auth.mum": "older", "harbor.auth.dad": "newer" });
  h.api.inheritLogin("mum", "dad", false);
  assert.equal(h.data.get("harbor.auth.dad"), "newer");
});

test("progress goes to the login's cloud; a title that can't be read isn't written over", async () => {
  const kept = {
    _id: "tt1",
    name: "Kept",
    type: "movie",
    removed: false,
    temp: false,
    _ctime: "then",
    state: { timesWatched: 2, watched: "bits", timeOffset: 5 },
  };
  const h = load({}, { tt1: kept, tt3: "unreachable" });
  await h.api.shareProgress("key", [
    entry("tt2", { type: "series", season: 1, episode: 4, t: 3_000 }),
    entry("tt1", { t: 2_000 }),
    entry("tt3"),
  ]);
  assert.deepEqual(
    h.sent.map((i) => i._id),
    ["tt1", "tt2"],
    "oldest first, so the order in Continue Watching holds",
  );
  const [film, show] = h.sent;
  assert.equal(film.removed, false, "still in the library");
  assert.equal(film.temp, false);
  assert.equal(film._ctime, "then");
  assert.equal(film.state?.timeOffset, 60_000);
  assert.equal(film.state?.timesWatched, 2);
  assert.equal(film.state?.watched, "bits");
  assert.equal(show.state?.video_id, "tt2:1:4");
  assert.equal(show.removed && show.temp, true, "Continue Watching only");
});

test("without a sign-in the heir gets the shared lists, and nobody else's progress", () => {
  const h = load({ "harbor.installed-addons.mum": "addons" });
  h.api.inheritLogin("mum", "dad");
  assert.equal(h.data.get("harbor.installed-addons.dad"), "addons");
  assert.deepEqual(h.calls, []);
});

test("at a sign-in a later place in the cloud stands, and what could not be read is owed", async () => {
  const at = (_id: string, t: number) => ({
    [_id]: { _id, removed: true, state: { lastWatched: new Date(t).toISOString() } },
  });
  const cloud = { ...at("tt1", 5_000), ...at("tt2", 1_000), ...at("tt4", 9_000) };
  const h = load({}, { ...cloud, tt3: "unreachable" });
  const entries = [
    entry("tt1", { t: 4_000 }),
    entry("tt2", { t: 4_000 }),
    entry("tt4", { t: 9_000 }),
    entry("tt5"),
  ];
  assert.equal(await h.api.shareProgress("key", entries, true), true);
  assert.deepEqual(h.sent.map((i) => i._id).sort(), ["tt2", "tt5"]);
  assert.equal(await h.api.shareProgress("key", [entry("tt3")], true), false);
  assert.equal(h.sent.length, 2);
});
