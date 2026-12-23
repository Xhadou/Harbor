// What the released app makes of Simkl's day, of a watchlist on its way to Trakt, and of the
// addresses and codes the trackers' settings read (macos/Harbor/Tests/HarborKitTests/Fixtures/tracker-shelves.json).
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-tracker-shelves-goldens.mjs
//
// The Swift tests only read the file; never edit it to make a test pass.

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

process.env.TZ = "UTC";
const now = Date.UTC(2026, 11, 24, 15, 0, 0);
const RealDate = Date;
globalThis.Date = class extends RealDate {
  constructor(...a) {
    super(...(a.length ? a : [now]));
  }
  static now() {
    return now;
  }
};
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
await import(path.join(root, "tests/_localstorage-stub.ts"));

const day = (n, hour = 12) => new RealDate(Date.UTC(2026, 11, 24 + n, hour)).toISOString();
const items = {
  1: { type: "show", title: "By its number", status: "watching" },
  2: { type: "show", title: "By IMDb", status: "plantowatch", imdb: "tt2" },
  3: { type: "show", title: "By TMDB", status: "watching", tmdb: 33 },
  4: { type: "anime", title: "By MyAnimeList", status: "watching", mal: 44 },
  5: { type: "anime", title: "By Kitsu", status: "plantowatch", kitsu: 55 },
  6: { type: "show", title: "Dropped", status: "dropped" },
  7: { type: "show", title: "Finished", status: "completed" },
  8: { type: "movie", title: "A film", status: "plantowatch", tmdb: 88 },
  9: { type: "show", title: "Too far off", status: "watching" },
  10: { type: "show", title: "Yesterday's", status: "watching" },
  11: { type: "show", title: "This morning's", status: "watching" },
};
const air = (simkl_id, date) => ({ simkl_id, date, episode: { season: 1, episode: 1 } });
const about = (title, ids = {}) => ({ title, ids });
const pages = {
  tv: {
    calendar: [
      air(1, day(5)), air(1, day(2)), air(902, day(1)), air(903, day(3)), air(6, day(1)), air(7, day(1)), air(908, day(1)),
      air(9, day(31)), air(10, day(-1)), air(11, day(0, 1)), air(999, day(1)), air(1000, day(1)), air(1, "not a day"),
    ],
    metadata: {
      1: about("x"), 902: about("x", { imdb: "tt2" }), 903: about("x", { tmdb: "33" }), 6: about("x"), 7: about("x"),
      908: about("x", { tmdb: 88 }), 9: about("x"), 10: about("x"), 11: about("x"), 999: about("Nobody's"),
    },
  },
  anime: {
    calendar: [air(904, day(4)), air(905, day(6))],
    metadata: { 904: about("x", { mal: "44" }), 905: about("x", { kitsu: 55 }) },
  },
};
const trending = {
  tv: [
    { title: "Show 1", release_date: "05/06/2024", ids: { simkl_id: 1, imdb: "tt1", tmdb: "11" } },
    { title: "Show 2", ids: { simkl_id: 2, tmdb: 12 } },
    { title: "Show 3", release_date: "", ids: { simkl_id: 3, imdb: "tt3" } },
  ],
  movies: [{ title: "Film 1", release_date: "01/02/1999", ids: { simkl_id: 4, imdb: "tt4" } }],
  anime: [
    { title: "Anime 1", ids: { simkl_id: 5, mal: "7", kitsu: "8" } },
    { title: "Anime film", anime_type: "movie", ids: { simkl_id: 6, mal: 9 } },
  ],
};

globalThis.fetch = async (url) => {
  const u = String(url);
  const page = u.includes("/trending/") ? trending : u.includes("/tv.json") ? pages.tv : pages.anime;
  return new Response(JSON.stringify(page), { status: 200 });
};
const { fetchSimklTrending } = await import(path.join(root, "src/lib/simkl/home-rails/cdn.ts"));
const { computeUpNextShows } = await import(path.join(root, "src/lib/simkl/home-rails/up-next.ts"));
const { planExport } = await import(path.join(root, "src/lib/trakt/watchlist-sync.ts"));
const { normalizeAvatarUrl } = await import(path.join(root, "src/lib/trakt/profile.ts"));
const { extractMalCode } = await import(path.join(root, "src/lib/mal/auth.ts"));

const cache = { items: {}, imdbToSimkl: {}, tmdbToSimkl: {}, malToSimkl: {}, kitsuToSimkl: {} };
for (const [k, i] of Object.entries(items)) {
  const n = Number(k);
  cache.items[k] = { simklId: n, type: i.type, title: i.title, status: i.status, year: null };
  if (i.imdb) cache.imdbToSimkl[i.imdb] = n;
  if (i.tmdb) cache.tmdbToSimkl[`${i.type === "movie" ? "movie" : "tv"}:${i.tmdb}`] = n;
  if (i.mal) cache.malToSimkl[String(i.mal)] = n;
  if (i.kitsu) cache.kitsuToSimkl[String(i.kitsu)] = n;
}

const list = [
  { id: "tt100", type: "movie" }, { id: "tt101", type: "series" }, { id: "tt101", type: "series" }, { id: "tmdb:movie:7", type: "movie" },
  { id: "tmdb:tv:8", type: "series" }, { id: "tmdb:tv:x", type: "series" }, { id: "kitsu:1", type: "series" }, { id: "mal:2", type: "movie" },
  { id: "anilist:3", type: "series" }, { id: "yt_id:abc", type: "channel" }, { id: "tt102:1:2", type: "series" }, { id: "tt103", type: "channel" }, { id: "", type: "movie" },
];
const faces = ["//walter.trakt.tv/a.jpg", "http://x.test/a.png", "https://x.test/a.png", "media.trakt.tv/images/a.webp", "  ", "nothing", "ftp://x.test/a"];
const codes = ["abc", ' "abc" ', "https://harbor.test/cb?code=a%2Fb&state=1", "harbor-mac://mal?state=1&code=xyz", "https://x.test/#code=q", ""];

writeFileSync(
  path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/tracker-shelves.json"),
  JSON.stringify(
    {
      now,
      today: Date.UTC(2026, 11, 24),
      items,
      pages: [pages.tv, pages.anime],
      upNext: (await computeUpNextShows(cache)).map((i) => i.title),
      trending: { page: trending, order: (await fetchSimklTrending()).map((i) => [i.type, i.title, i.year ?? null, i.ids.imdb ?? null, i.ids.tmdb ?? null]) },
      export: { list, plan: planExport(list) },
      faces: faces.map((f) => [f, normalizeAvatarUrl(f)]),
      codes: codes.map((c) => [c, extractMalCode(c)]),
    },
    null,
    1,
  ) + "\n",
);
process.exit(0);
