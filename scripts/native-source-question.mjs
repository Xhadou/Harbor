// What the released app asks each addon and checks the answers by, for SourceQuestionTests.swift.
// node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-source-question.mjs
import { writeFileSync } from "node:fs";

const kept = new Map();
globalThis.localStorage ??= {
  getItem: (k) => kept.get(k) ?? null,
  setItem: (k, v) => void kept.set(k, v),
  removeItem: (k) => void kept.delete(k),
};
globalThis.window ??= globalThis;
window.addEventListener ??= () => {};
window.dispatchEvent ??= () => true;
const { buildStreamIds } = await import("@/lib/streams/stream-ids");
const { buildEpisodePipelineInput } = await import("@/lib/streams/episode-pipeline-input");
const { fetchAddonStreams } = await import("@/lib/streams/addons");
const { findAnimeEntryNumber, animeCoordPairs } = await import("@/lib/streams/anime-identity-core");

const addon = (n, types, idPrefixes, more = {}) => ({
  transportUrl: `https://${n}.test/manifest.json`,
  manifest: {
    id: `org.${n}`,
    name: n,
    types: types ?? ["movie", "series"],
    resources: [{ name: "stream", types, idPrefixes }],
    catalogs: [],
    ...more,
  },
});
const addons = [
  addon("imdb", ["movie", "series"], ["tt"]),
  addon("kitsu", ["movie", "series"], ["kitsu:"]),
  addon("mal", ["series"], ["mal:", "anilist:"]),
  addon("both", ["movie", "series"], ["tt", "kitsu"]),
  addon("tmdb", ["movie", "series"], ["tmdb:"]),
  addon("tt-tmdb", ["movie", "series"], ["tt", "tmdb:"]),
  addon("empty", ["movie", "series"], []),
  addon("own", ["Movies", "clips"], ["own:"]),
  addon("own2", ["movie", "clips", "series"], ["own:"]),
  addon("lists", undefined, undefined, { resources: ["catalog"] }),
  addon("aiostatus", ["movie", "series"], ["tt"], { id: "com.aiostatus.addon", name: "AIOStatus" }),
  addon("local", ["movie", "series"], ["tt"], { id: "org.stremio.local", name: "Local Files" }),
];
const m = (id, type, more = {}) => ({ id, type, name: "A Title", releaseInfo: "2020", ...more });
const videos = [
  { meta: m("tt1", "movie") },
  { meta: m("tt1", "movie", { behaviorHints: { defaultVideoId: "tt99" } }) },
  { meta: m("tmdb:movie:5", "movie"), imdb: "tt5" },
  { meta: m("tmdb:movie:5", "movie") },
  { meta: m("kitsu:7", "movie"), imdb: "tt7" },
  { meta: m("mal:8", "movie") },
  { meta: m("own:9", "movie") },
  {
    meta: m("own:9", "movie", {
      addonOrigin: { id: "org.own2", name: "own2", base: "https://own2.test" },
    }),
  },
  {
    meta: m("own:c", "clips", {
      addonOrigin: { id: "org.own2", name: "own2", base: "https://own2.test" },
    }),
  },
  { meta: m("tt1", "series"), ep: { season: 2, episode: 3, videoId: "tt1:2:3" } },
  {
    meta: m("tt1", "series", {
      addonOrigin: { id: "org.kitsu", name: "kitsu", base: "https://kitsu.test" },
    }),
    ep: { season: 2, episode: 3, videoId: "tt1:2:3" },
  },
  {
    meta: m("tt1", "series"),
    ep: { season: 1, episode: 4, videoId: "tt1:1:4" },
    entry: "kitsu:40:4",
  },
  {
    meta: m("tt1", "series"),
    ep: { season: 3, episode: 2, videoId: "tt1:3:2" },
    entry: "kitsu:43:2",
  },
  {
    meta: m("tmdb:tv:6", "series"),
    ep: { season: 1, episode: 2, videoId: "tmdb:tv:6:1:2" },
    imdb: "tt6",
  },
  { meta: m("tmdb:tv:6", "series"), ep: { season: 1, episode: 2 } },
  {
    meta: m("kitsu:7", "series"),
    ep: {
      season: 1,
      episode: 5,
      videoId: "kitsu:7:5",
      kitsuStreamId: "kitsu:7:5",
      imdbSeason: 1,
      imdbEpisode: 5,
    },
    imdb: "tt7",
  },
  {
    meta: m("kitsu:7", "series"),
    ep: {
      season: 1,
      episode: 5,
      videoId: "kitsu:7:5",
      kitsuStreamId: "kitsu:7:5",
      imdbSeason: 3,
      imdbEpisode: 30,
    },
    imdb: "tt7",
  },
  {
    meta: m("mal:8", "series"),
    ep: { season: 1, episode: 5, videoId: "mal:8:5", imdbSeason: 2, imdbEpisode: 5 },
    imdb: "tt8",
  },
  {
    meta: m("mal:8", "series"),
    ep: { season: 2, episode: 5, imdbSeason: 2, imdbEpisode: 5 },
    imdb: "tt8",
  },
  {
    meta: m("mal:8", "series"),
    ep: { season: 1, episode: 5, videoId: "mal:8:5", imdbSeason: 2, imdbEpisode: 5 },
    imdb: "tt8",
    entry: "kitsu:80:5",
  },
  {
    meta: m("kitsu:7", "series"),
    ep: { season: 0, episode: 1, imdbSeason: 0, imdbEpisode: 2 },
    imdb: "tt7",
  },
  {
    meta: m("own:s", "series", {
      addonOrigin: { id: "org.own2", name: "own2", base: "https://own2.test" },
    }),
    ep: { season: 1, episode: 2, videoId: "own:s-e2" },
  },
];
const cases = [];
for (const v of videos)
  for (const prefer of [true, false])
    for (const verified of [true, false]) {
      const imdb = v.meta.id.startsWith("tt") ? v.meta.id : (v.imdb ?? null);
      let ids = buildStreamIds(v.meta.id, v.ep, imdb, v.meta.behaviorHints?.defaultVideoId);
      if (v.entry) ids = [v.entry, ...ids.filter((x) => x !== v.entry)];
      const input = buildEpisodePipelineInput({
        meta: v.meta,
        episode: v.ep,
        imdbId: imdb,
        imdbIdVerified: verified || v.meta.id.startsWith("tt"),
        streamIds: ids,
        addons,
        debrids: [],
        settings: {
          animePreferImdbStreams: prefer,
          pluginsEnabled: false,
          addonTimeoutSec: 8,
          streamPriority: [],
          preferredLanguages: [],
          bandwidthMbps: 0,
          streamSort: "addon",
        },
        strictMode: true,
        filterDisabled: false,
      });
      const asked = [];
      globalThis.fetch = async (url) => {
        asked.push(String(url));
        return new Response(JSON.stringify({ streams: [] }), {
          status: 200,
          headers: { "content-type": "application/json" },
        });
      };
      await fetchAddonStreams(
        input.addons,
        input.request,
        new AbortController().signal,
        undefined,
        undefined,
        5000,
        null,
        input.forcedAddonBases,
      );
      cases.push({
        meta: v.meta.id,
        type: v.meta.type,
        defaultVideo: v.meta.behaviorHints?.defaultVideoId,
        origin: v.meta.addonOrigin?.base,
        ep: v.ep,
        imdb,
        entry: v.entry,
        prefer,
        verified: verified || v.meta.id.startsWith("tt"),
        ids,
        asked: [...new Set(asked)].sort(),
        season: input.trust.expectedSeason,
        episode: input.trust.expectedEpisode,
        anime: input.isAnime,
        absolute: input.animeAbsoluteEpisode ?? null,
        aliases: input.animeEpisodeAliases ? [...input.animeEpisodeAliases] : null,
        disabled: input.trust.disabled,
        addonId: input.score.preferAddonId ?? null,
      });
    }
const maps = [
  {
    episodes: {
      1: { seasonNumber: 1, episodeNumber: 1 },
      2: { seasonNumber: 1, episodeNumber: 2 },
      3: { seasonNumber: 2, episodeNumber: 1 },
    },
  },
  { episodes: { 1: {}, 2: {}, 3: { absoluteEpisodeNumber: 30 } } },
  {
    episodes: {
      S1: { seasonNumber: 0, episodeNumber: 1 },
      13: { seasonNumber: 2, episodeNumber: 1, absoluteEpisodeNumber: 25 },
      x: { seasonNumber: 2, episodeNumber: 2, absoluteEpisodeNumber: 26 },
    },
  },
  { episodes: {} },
  null,
];
const numbers = [];
maps.forEach((map, i) => {
  for (const e of [
    { season: 1, episode: 1 },
    { season: 1, episode: 2 },
    { season: 2, episode: 1 },
    { season: 2, episode: 2 },
    { season: 1, episode: 30 },
    { season: 3, episode: 1 },
    { season: 1, episode: 1, imdbSeason: 2, imdbEpisode: 1 },
    { season: 4, episode: 2, imdbSeason: 1, imdbEpisode: 2 },
  ])
    numbers.push({ map: i, ep: e, number: findAnimeEntryNumber(map, animeCoordPairs(e)) });
});
writeFileSync(
  "macos/Harbor/Tests/HarborKitTests/Fixtures/source-question.json",
  JSON.stringify({
    addons: addons.map((a) => ({ transportUrl: a.transportUrl, manifest: a.manifest })),
    cases,
    maps,
    numbers,
  }),
);
console.log(cases.length, numbers.length);
process.exit(0);
