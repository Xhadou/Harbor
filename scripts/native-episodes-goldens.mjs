// How the current app builds TheTVDB's episode orders (src/lib/providers/tvdb-order.ts), searches
// episodes and counts down to them, for the Swift port to be held against. TheTVDB is made up here.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-episodes-goldens.mjs

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const src = (p) => import(pathToFileURL(path.join(root, "src/lib", p)).href);
const stored = new Map();
globalThis.localStorage = {
  getItem: (k) => stored.get(k) ?? null,
  setItem: (k, v) => stored.set(k, String(v)),
  removeItem: (k) => stored.delete(k),
};

const E = (id, seasonNumber, number, name, more = {}) => ({
  id,
  seasonNumber,
  number,
  name,
  ...more,
});
const type = (t, name) => ({ type: t, name });
const official = type("official", "Aired Order");
const dvd = type("dvd", "DVD Order");
const eng = (rows) =>
  rows.map(([id, name, overview]) => ({ id, number: 1, seasonNumber: 1, name, overview }));
const lists = {
  // An anime: Japanese at the source, a special, a name that isn't there yet, one aired twice.
  default: [
    E(1, 1, 1, "始まり", {
      aired: "2020-01-05",
      runtime: 24,
      image: "/banners/1.jpg",
      overview: "日本語",
    }),
    E(2, 1, 2, "続き", { aired: "2020-01-12", image: "https://pictures.example/2.jpg" }),
    E(3, 2, 1, "TBA", { aired: "2021-01-03", image: "banners/3.jpg" }),
    E(3, 2, 1, "again", { aired: "2021-01-03" }),
    E(4, 2, 2, "Episode 4", { aired: null }),
    E(9, 0, 1, "OVA", { aired: "2020-06-01" }),
    { id: null, number: 3, seasonNumber: 1, name: "broken" },
    { id: 10, number: 3, name: "No season" },
  ],
  "default/eng": eng([
    [1, "The Beginning", "In English"],
    [2, " ", null],
    [3, "A Real Name", "TBD"],
    [4, "TBA", ""],
  ]),
  "default/fra": eng([
    [1, "Le début", ""],
    [3, "À déterminer", "Une histoire"],
    [4, "tba", "tba"],
  ]),
  // The discs put a special between two episodes and cut one in two halves.
  dvd: [
    E(1, 1, 1, "始まり", { aired: "2020-01-05" }),
    E(9, 1, 2, "OVA", { aired: "2020-06-01" }),
    E(2, 1, 3, "続き", { aired: "2020-01-12" }),
    E(3, 2, 1, "TBA", { aired: "2021-01-03" }),
    E(11, 2, 2, "Second half", { aired: "2021-01-03" }),
  ],
  "dvd/eng": eng([[9, "The Special", "Between"]]),
  // Three aired where thirteen stands here: both then go by their place in this order.
  alternate: [E(12, 3, 1, "z"), E(3, 2, 5, "x"), E(13, 2, 1, "y")],
  absolute: [
    E(1, 1, 1, "始まり", { absoluteNumber: 1 }),
    E(2, 1, 2, "続き", { absoluteNumber: 2 }),
    E(9, 1, 3, "OVA", { absoluteNumber: 3 }),
    E(12, 1, 1, "clash", { absoluteNumber: 4 }),
  ],
  regional: [],
};
const seasons = [
  { id: 101, number: 1, name: "シーズン1", type: official, image: "/s1.jpg" },
  { id: 102, number: 2, name: "The Return", type: official },
  { id: 100, number: 0, name: "", type: official },
  { id: 111, number: 1, name: "Box One", type: dvd },
  { id: 112, number: 2, name: "", type: dvd },
  { id: 113, number: 3, name: "", type: type("alternate", "") },
  { id: 114, number: 1, name: "", type: type("absolute", "Absolute Order") },
  { id: 115, number: 1, name: "", type: type("regional", "Regional Order") },
  { id: 116, number: 1, name: "", type: type("altdvd", "Alternate DVD Order") },
];
const names = {
  101: "The First Arc",
  102: "Season 2",
  100: "Bonus Stories",
  111: "箱",
  112: "Second Box",
};

const answers = {
  "/login": { token: "t" },
  "/search/remoteid/tt0000001": [
    { type: "movie", tvdb_id: "7" },
    { series: { id: 55, name: "It" } },
  ],
  "/search/remoteid/tt0000002": [{ type: "series", tvdb_id: "55" }],
  "/search/remoteid/tt0000003": [],
  "/series/55/extended?short=true": { seasons },
};
for (const [slug, episodes] of Object.entries(lists))
  answers[`/series/55/episodes/${slug}?page=0`] = { episodes };
for (const [id, name] of Object.entries(names))
  answers[`/seasons/${id}/translations/eng`] = { name };

globalThis.fetch = async (url) => {
  const at = String(url?.url ?? url).replace("https://api4.thetvdb.com/v4", "");
  const data = answers[at];
  return new Response(JSON.stringify({ data: data ?? null }), {
    status: data === undefined ? 404 : 200,
  });
};

const { fetchTvdbOrder, waitForTvdbSeasonNames } = await src("providers/tvdb-order.ts");
const { tvdbSeasonTypes, tvdbLangFromIso1, tvdbSeriesByRemote } = await src("providers/tvdb.ts");
const { matchingEpisodeVideos } = await src("episode-search.ts");
const { episodeReleaseCountdown } = await src("episode-release-countdown.ts");
const { isGenericSeasonName } = await src("season-name.ts");
const { firstRealEpisodeText } = await src("providers/episode-placeholder.ts");

const plain = (o) =>
  o && {
    seasons: o.seasons.map((s) => ({
      number: s.seasonNumber,
      name: s.name,
      episodes: o.bySeason.get(s.seasonNumber).map((e) => ({
        id: e.id,
        season: e.seasonNumber,
        episode: e.episodeNumber,
        name: e.name || null,
        overview: e.overview || null,
        still: e.stillUrl ?? null,
        aired: e.airDate,
        runtime: e.runtime,
      })),
    })),
  };
const orders = [];
for (const kind of ["aired", "dvd", "absolute", "tvdbabsolute", "alternate", "regional"])
  for (const lang of ["eng", "fra"]) {
    const o = await fetchTvdbOrder("key", "tt0000001", kind, lang);
    orders.push({
      kind,
      lang,
      order: plain(o),
      named: o && plain(await waitForTvdbSeasonNames(o)),
    });
  }

const videos = [
  { id: "a", season: 1, episode: 1, name: "Pilot", overview: "It begins" },
  { id: "b", season: 1, episode: 10, title: "The Tenth" },
  { id: "c", season: 2, episode: 1, name: "ÉTÉ" },
  { id: "d", season: 0, episode: 1, name: "Pilot, uncut" },
];
const now = Date.UTC(2026, 11, 23, 9, 30, 20);
const dates = [
  null,
  "",
  "soon",
  "2026-12-23",
  "2026-12-24",
  "2026-12-24T00:00:00.000Z",
  "2026-12-24T00:00Z",
  "2027-02-30",
  "2026-12-23T09:30:21Z",
  "2026-12-23T09:30:20Z",
  "2026-12-25T10:00:00.000Z",
  "2026-12-25T10:00Z",
  "2026-12-25T20:00:00-05:00",
  "2026-12-25T20:00:00",
  "2027-01-23",
  "2026-13-01",
  "2026-12-24 10:00",
];
writeFileSync(
  path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/episodes.json"),
  JSON.stringify(
    {
      answers,
      series: await Promise.all(
        ["tt0000001", "tt0000002", "tt0000003"].map(async (id) => ({
          id,
          series: await tvdbSeriesByRemote("key", id),
        })),
      ),
      kinds: await tvdbSeasonTypes("key", 55),
      orders,
      languages: ["en", "fr-FR", "pt-BR", "xx", "", "JA"].map((c) => [c, tvdbLangFromIso1(c)]),
      videos,
      searches: ["pilot", "s2e1", "1", "10", " été ", "begins", "", "nothing"].map((q) => ({
        q,
        ids: matchingEpisodeVideos(videos, q).map((v) => v.id),
      })),
      now,
      countdowns: dates.map((value) => ({ value, left: episodeReleaseCountdown(value, now) })),
      seasonNames: [
        ["Season 1", 1],
        ["Season 1", 2],
        ["season 01", 1],
        ["Staffel 3", 3],
        ["Specials", 0],
        ["Extras", 0],
        ["第 2 季", 2],
        ["第2季", 2],
        ["2. Sezon", 2],
        ["The Return", 2],
        ["", 1],
        ["Season 1: War", 1],
        ["シーズン 1", 1],
        ["Temporada 4", 4],
      ].map(([name, number]) => ({ name, number, generic: isGenericSeasonName(name, number) })),
      words: [
        ["TBA", "Real"],
        ["tbd", "n/a"],
        [" ", null, "Episode 5", "Real"],
        ["Unknown Pleasures", "x"],
        ["To Be Announced"],
        ["TBAs", "x"],
        [],
      ].map((all) => ({ all, first: firstRealEpisodeText(all) ?? null })),
    },
    null,
    1,
  ) + "\n",
);
process.exit(0);
