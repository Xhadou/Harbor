// Which entry of the anime lists an episode belongs to, as the released app decides it
// (macos/Harbor/Tests/HarborKitTests/Fixtures/anime-entries.json).
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-anime-entries-goldens.mjs
//
// The Swift tests only read the file; never edit it to make a test pass.

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
await import(path.join(root, "tests/_localstorage-stub.ts"));
const { animeCoordPairs, findAnimeEntryNumber } = await import(
  path.join(root, "src/lib/streams/anime-identity-core.ts")
);
const { resolveTrackerAnimeEntry } = await import(
  path.join(root, "src/lib/anime-tracker-entry.ts")
);

const run = (season, from, count, start = 1, absolute = null) =>
  Object.fromEntries(
    Array.from({ length: count }, (_, i) => [
      String(start + i),
      {
        ...(season == null ? {} : { seasonNumber: season, episodeNumber: from + i }),
        ...(absolute == null ? {} : { absoluteEpisodeNumber: absolute + i }),
      },
    ]),
  );
const pages = {
  // Three seasons, one entry each.
  1: {
    mappings: { kitsu_id: 1, anilist_id: 101, mal_id: 201 },
    episodes: { ...run(1, 1, 12), S1: { seasonNumber: 0, episodeNumber: 1 } },
  },
  2: { mappings: { kitsu_id: 2, anilist_id: 102, mal_id: 202 }, episodes: run(2, 1, 12) },
  // Just out: only its own numbers are known.
  3: { mappings: { kitsu_id: 3, anilist_id: 103, mal_id: 203 }, episodes: run(null, 1, 3) },
  // One entry over every season.
  10: {
    mappings: { kitsu_id: 10, anilist_id: 110, mal_id: 210 },
    episodes: { ...run(1, 1, 8, 1, 1), ...run(2, 1, 22, 9, 9), ...run(22, 1, 5, 1089, 1089) },
  },
  // The second half of a season is an entry of its own.
  20: {
    mappings: { kitsu_id: 20, anilist_id: 120, mal_id: 220 },
    episodes: { ...run(1, 13, 12), x: { seasonNumber: 1, episodeNumber: 30 } },
  },
  30: { mappings: { kitsu_id: 30, anilist_id: 130, mal_id: 230 }, episodes: {} },
  // Attack on Titan: the third and the fourth season are two entries each. 46 isn't listed yet.
  40: { mappings: { kitsu_id: 40, anilist_id: 140, mal_id: 240 }, episodes: run(1, 1, 25) },
  41: { mappings: { kitsu_id: 41, anilist_id: 141, mal_id: 241 }, episodes: run(2, 1, 12) },
  42: { mappings: { kitsu_id: 42, anilist_id: 142, mal_id: 242 }, episodes: run(3, 1, 12) },
  43: { mappings: { kitsu_id: 43, anilist_id: 143, mal_id: 243 }, episodes: run(3, 13, 10) },
  44: { mappings: { kitsu_id: 44, anilist_id: 144, mal_id: 244 }, episodes: run(4, 1, 16) },
  45: { mappings: { kitsu_id: 45, anilist_id: 145, mal_id: 245 }, episodes: run(4, 17, 12) },
  // Spy x Family: the first season is two entries.
  50: { mappings: { kitsu_id: 50, anilist_id: 150, mal_id: 250 }, episodes: run(1, 1, 12) },
  51: { mappings: { kitsu_id: 51, anilist_id: 151, mal_id: 251 }, episodes: run(1, 13, 13) },
  52: { mappings: { kitsu_id: 52, anilist_id: 152, mal_id: 252 }, episodes: run(2, 1, 12) },
};
const sequels = {
  101: [102, 103],
  130: [131],
  140: [141, 142, 143, 144, 145, 146],
  150: [151, 152],
};
const kitsuOf = {
  102: 2,
  103: 3,
  141: 41,
  142: 42,
  143: 43,
  144: 44,
  145: 45,
  151: 51,
  152: 52,
};

const asks = [
  [1, 1, 5],
  [1, 1, 40],
  [1, 2, 3],
  [1, 2, 40],
  [1, 3, 2],
  [1, 4, 1],
  [1, 0, 1],
  [1, 1, 5, 2, 7],
  [10, 1, 3],
  [10, 2, 1],
  [10, 22, 3],
  [10, 22, 9],
  [10, 5, 1],
  [10, 23, 1],
  [20, 1, 13],
  [20, 1, 2],
  [20, 1, 30],
  [30, 1, 4],
  [30, 2, 4],
  [30, 3, 4],
  [3, 1, 2],
  [3, 2, 2],
  [40, 2, 3],
  [40, 3, 5],
  [40, 3, 13],
  [40, 4, 1],
  [40, 4, 17],
  // Just out, before the list knows it.
  [40, 4, 30],
  [40, 5, 1],
  [40, 6, 1],
  [40, 7, 1, 4, 20],
  [50, 1, 14],
  [50, 2, 1],
];
const out = [];
for (const [base, season, episode, imdbSeason, imdbEpisode] of asks) {
  const coords = { season, episode, imdbSeason, imdbEpisode };
  const got = await resolveTrackerAnimeEntry("tt1", coords, {
    baseKitsuId: async () => base,
    azByKitsu: async (k) => pages[k] ?? null,
    azByAnilist: async (a) => pages[kitsuOf[a]] ?? null,
    anilistOfKitsu: async (k) => pages[k]?.mappings.anilist_id ?? null,
    sequels: async (a) => ({ entries: (sequels[a] ?? []).map((id) => ({ id })), whole: true }),
    kitsuOfAnilist: async (a) => kitsuOf[a] ?? null,
  });
  out.push({
    base,
    listed: [season, episode],
    aired: imdbSeason == null ? null : [imdbSeason, imdbEpisode],
    pairs: animeCoordPairs(coords),
    number: findAnimeEntryNumber(pages[base], animeCoordPairs(coords)),
    entry: got && { id: got.id, episode: got.episode },
  });
}
writeFileSync(
  path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/anime-entries.json"),
  JSON.stringify({ pages, sequels, asks: out }, null, 1) + "\n",
);
process.exit(0);
