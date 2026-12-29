// What the current app's library repair (src/lib/stremio-library-repair.ts, anime-cw-repair.ts) sends
// back for a library of odd items, for the Swift port to be held against.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-repair-goldens.mjs

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const src = (p) => import(pathToFileURL(path.join(root, "src", p)).href);
const { repairStremioLibrary } = await src("lib/stremio-library-repair.ts");
const { isCorruptAnimeEntry } = await src("lib/anime-cw-repair.ts");

const state = {
  lastWatched: "2026-01-02T03:04:05.000Z",
  timeWatched: 10,
  timeOffset: 20,
  overallTimeWatched: 30,
  timesWatched: 1,
  flaggedWatched: 0,
  duration: 40,
  video_id: "tt1:1:2",
  watched: "tt1:1:2:5:eJyT",
  lastVidReleased: null,
  noNotif: false,
};
const hints = { defaultVideoId: null, featuredVideoId: null, hasScheduledVideos: false };
const clean = {
  _id: "tt1",
  name: "Clean",
  type: "series",
  poster: "https://p.example/1.jpg",
  posterShape: "poster",
  removed: false,
  temp: false,
  _ctime: "2026-01-01T00:00:00.000Z",
  _mtime: "2026-01-01T00:00:00.000Z",
  state,
  behaviorHints: hints,
};
const items = [
  clean,
  { ...clean, _id: "tt2", name: "One field too many", isAnime: true },
  { ...clean, _id: "tt3", poster: undefined, posterShape: "round", removed: "yes", temp: null },
  {
    ...clean,
    _id: "tt4",
    state: {
      ...state,
      video_id: undefined,
      videoId: "tt4:1:1",
      season: 1,
      timeOffset: "20",
      duration: null,
    },
  },
  { ...clean, _id: "tt5", state: { ...state, watched: "eJyT" } },
  { ...clean, _id: "tt6", state: { ...state, watched: "tt6:x:eJyT" } },
  { ...clean, _id: "tt7", state: { ...state, watched: " 12abc:eJyT:" } },
  { ...clean, _id: "tt8", state: { ...state, watched: "a: 12abc:eJyT" } },
  { ...clean, _id: "tt9", state: null, behaviorHints: "none", name: 7, type: null },
  { _id: "tt10" },
  { ...clean, _id: "kitsu:1", extra: 1 },
  { ...clean, _id: "kitsu:2", extra: 1, removed: true },
  { ...clean, _id: "mal:3", extra: 1, removed: true, temp: true },
  { name: "No id" },
  "not an item",
  null,
  { ...clean, _id: "tt11", state: { ...state, video_id: "kitsu:5:2" } },
  { ...clean, _id: "tt12", removed: true, state: { ...state, video_id: "mal:5" } },
  {
    ...clean,
    _id: "tt13",
    removed: true,
    temp: true,
    state: { ...state, video_id: "anilist:5:1" },
  },
  { ...clean, _id: "tt14:1", state: { ...state, video_id: "anidb:5" } },
  ...Array.from({ length: 30 }, (_, i) => ({ ...clean, _id: `tt1${100 + i}`, junk: i })),
].map((i) => JSON.parse(JSON.stringify(i ?? null)));

const NOW = "2026-02-03T04:05:06.000Z";
const RealDate = Date;
globalThis.Date = class extends RealDate {
  constructor(...a) {
    super(...(a.length ? a : [NOW]));
  }
};
const puts = [];
globalThis.fetch = async (url, init) => {
  const body = JSON.parse(init.body);
  const at = url.split("/").pop();
  if (at === "datastorePut") puts.push(body.changes);
  const result =
    at === "datastoreMeta"
      ? items.map((i, n) => [i?._id ?? `row${n}`, 1])
      : at === "datastoreGet"
        ? items
        : { success: true };
  return new Response(JSON.stringify({ result }));
};
const steps = [];
const result = await repairStremioLibrary("key", (p) => steps.push(p));
const corrupt = items
  .filter((i) => i && typeof i === "object" && i._id && isCorruptAnimeEntry(i))
  .map((i) => i._id);
const out = path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/library-repair.json");
writeFileSync(
  out,
  JSON.stringify({ now: RealDate.parse(NOW), items, puts, result, steps, corrupt }, null, 1) + "\n",
);
console.log(
  result,
  puts.map((p) => p.length),
  corrupt,
);
