// What the current app learns from what a profile does with titles (src/lib/discover) and the rows
// Discover draws from it (src/lib/feed/daily-rows.ts), for the Swift port to be held against.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-taste-goldens.mjs

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const src = (p) => import(pathToFileURL(path.join(root, "src/lib", p)).href);
const now = Date.parse("2026-12-22T12:00:00Z");
Date.now = () => now;
const day = 86_400_000;

const { buildAffinity, score } = await src("discover/affinity.ts");
const { profileFromMeta } = await src("discover/profile.ts");
const { selectDailyRows } = await src("feed/daily-rows.ts");

const made = (cast, directors, creators, genres, keywords, decade, language) => ({
  cast,
  directors,
  creators,
  genres,
  keywords,
  decade,
  language,
});
const thriller = made([1, 2], [500], [], ["Crime", "Thriller"], [70, 71], "1990s", "en");
const korean = made([3, 2], [501], [], ["Thriller", "Drama"], [70], "2010s", "ko");
const show = made([4], [], [600], ["Drama", "Sci-Fi & Fantasy"], [72], "2020s", "en");
const comedy = made([5], [502], [], ["Comedy"], [], "1980s", "fr");
const E = (id, kind, ago, meta) => ({ id, kind, ts: now - ago * day, meta });
const lives = {
  nothing: [],
  "opened one": [E("tmdb:movie:1", "open", 0, thriller)],
  "a few weeks": [
    E("tmdb:movie:1", "open", 30, thriller),
    E("tmdb:movie:1", "dwell", 30, thriller),
    E("tmdb:movie:1", "watched", 29, thriller),
    E("tt2", "play", 12, korean),
    E("tt2", "watched", 12, korean),
    E("tmdb:tv:3", "play", 2, show),
    E("tt9", "watchlist", 1),
    E("tmdb:movie:4", "open", 400, comedy),
  ],
  refused: [E("a", "vote_down", 1, comedy), E("b", "vote_up", 3, korean)],
};
const settings = {
  tmdbKey: "k",
  region: "US",
  streaming: { netflix: true, hulu: true },
  tmdbLanguage: "en-US",
  uiLanguage: "en",
  preferredLanguages: [],
  feedLocaleBias: false,
};
const cards = [
  { id: "x", genres: ["Crime", "Thriller"], releaseInfo: "1995" },
  { id: "y", genres: ["Drama"], releaseInfo: "2019-2023" },
  { id: "z", genres: [], releaseInfo: "" },
];

const out = [];
for (const [name, events] of Object.entries(lives)) {
  const affinity = buildAffinity(events, now);
  const rows = {};
  for (const d of ["2026-12-22", "2026-12-23", "2027-01-04"]) {
    globalThis.localStorage?.removeItem?.("harbor.discover.rows.v1");
    // The rows of one day are kept by when the taste was made.
    const list = selectDailyRows("k", { ...affinity, lastUpdated: `${name}${d}` }, settings, 14, new Date(`${d}T12:00:00Z`));
    rows[d] = list.map((r) => [r.id, r.shelf.title, r.shelf.kicker ?? null]);
  }
  out.push({ name, events, affinity, scores: cards.map((m) => score(profileFromMeta(m), affinity)), rows });
}
const file = path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/taste.json");
writeFileSync(file, `${JSON.stringify({ now, cards, lives: out }, null, 1)}\n`);
console.log(`${out.length} tastes`);
