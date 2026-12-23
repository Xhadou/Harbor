// How the current app makes and steers a voyage (src/lib/voyage), with chance and Cinemeta played by
// this file, for the Swift port to be held against.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-voyage-goldens.mjs

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const src = (p) => import(pathToFileURL(path.join(root, "src/lib", p)).href);

const held = new Map();
globalThis.localStorage = {
  getItem: (k) => held.get(k) ?? null,
  setItem: (k, v) => void held.set(k, String(v)),
  removeItem: (k) => void held.delete(k),
  key: (i) => [...held.keys()][i] ?? null,
  get length() {
    return held.size;
  },
};
globalThis.window ??= { location: { hostname: "tauri.localhost", href: "http://tauri.localhost/", protocol: "http:", origin: "http://tauri.localhost" }, addEventListener() {}, removeEventListener() {}, dispatchEvent() {}, setTimeout, clearTimeout };

let s = 0;
const chance = (seed) => (s = seed);
Math.random = () => {
  s = (s + 0x6d2b79f5) | 0;
  let t = s;
  t = Math.imul(t ^ (t >>> 15), t | 1);
  t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
  return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};

const GENRES = ["Crime", "Drama", "Thriller", "Comedy", "Action"];
const film = (id, genres, more = {}) => ({
  id,
  type: "movie",
  name: `Film ${id}`,
  poster: `https://p/${id}`,
  background: `https://b/${id}`,
  releaseInfo: "2001",
  genres,
  ...more,
});
const genresOf = (n) => [GENRES[n % 2 ? 0 : n % 5], GENRES[(n * 3) % 5]].filter((g, i, a) => a.indexOf(g) === i);
let last = 16;
const answers = (url) => {
  const meta = /\/meta\/movie\/(tt\d+)\.json/.exec(url);
  if (meta) {
    if (meta[1] === "tt0099685") return {};
    return { meta: film(meta[1], ["Crime", "Drama"], meta[1] === "tt0407887" ? { poster: "" } : {}) };
  }
  const list = /\/catalog\/movie\/top(?:\/([^.]*))?\.json/.exec(url);
  if (!list) throw new Error(url);
  const skip = Number(/skip=(\d+)/.exec(list[1] ?? "")?.[1] ?? 0);
  if (skip / 50 >= last) return { metas: [] };
  return { metas: Array.from({ length: 12 }, (_, i) => film(`x${skip + i}`, genresOf(skip + i))) };
};
globalThis.fetch = async (input) => {
  const body = JSON.stringify(answers(String(input.url ?? input)));
  return new Response(body, { status: 200, headers: { "content-type": "application/json" } });
};

const { generatePool, deeperPool } = await src("voyage/generate.ts");
const { VOYAGE_THEMES, themeById } = await src("voyage/themes.ts");
const store = await src("voyage/store.ts");
const read = () => JSON.parse(held.get("harbor.voyage.v1"));
const short = () => {
  const { active: v, ...rest } = read();
  return { ...rest, lastSail: undefined, v: v && { ...v, id: undefined, createdAt: undefined, pool: v.pool.map((m) => m.id) } };
};
const ids = (l) => l.map((m) => m.id);

const pools = [];
for (const [theme, seed, gone] of [
  ["heist", 1, []],
  ["heist", 2, ["tt0240772", "x1"]],
  ["uncharted", 3, []],
]) {
  chance(seed);
  const exclude = { ids: new Set(gone), titles: new Set(["filmx3"]) };
  const pool = ids(await generatePool(themeById(theme), exclude));
  chance(seed);
  const deeper = ids(await deeperPool(themeById(theme), exclude, 1));
  pools.push({ theme, seed, gone, pool, deeper });
}

// One voyage, step by step: the third film is the last.
const steps = [];
const note = (what) => steps.push({ what, ...short() });
chance(9);
await store.startVoyage(themeById("heist"), 3);
note("start");
store.rerollHeadings();
note("reroll");
store.chooseHeading(read().active.headingIds[1]);
note("choose");
store.chooseHeading(read().active.headingIds[0]);
note("choose");
store.undoPick();
note("undo");
store.chooseHeading(read().active.headingIds[2]);
note("choose");
store.chooseHeading(read().active.headingIds[0]);
note("choose");
store.launchVoyage();
note("launch");

const file = path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/voyage.json");
writeFileSync(file, `${JSON.stringify({ themes: VOYAGE_THEMES, pools, steps }, null, 1)}\n`);
console.log(`${pools.length} pools, ${steps.length} steps`);
process.exit(0);
