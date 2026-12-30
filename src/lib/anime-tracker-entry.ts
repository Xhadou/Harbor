import {
  aniZipByAnilist,
  aniZipByKitsu,
  aniZipUnreachable,
  type AniZipMapping,
} from "@/lib/providers/anizip";
import {
  animeMappingByKitsu,
  imdbToKitsu,
  kitsuToAnilist,
  tmdbTvToKitsu,
} from "@/lib/providers/anime-mapping";
import { resolveExternalKitsuId } from "@/lib/providers/anime-entry";
import { parseKitsuId } from "@/lib/providers/kitsu";
import {
  animeCoordPairs,
  findAnimeEntryNumber,
  type AnimeEpisodeCoords,
} from "@/lib/streams/anime-identity-core";

export type TrackerAnimeEntry = { id: string; episode: number; baseId: string };

export type TrackerEntryDeps = {
  baseKitsuId: (metaId: string) => Promise<number | null>;
  /** Null where there is no page; rejects where it could not be reached. */
  azByKitsu: (kitsuId: number) => Promise<AniZipMapping | null>;
  azByAnilist: (anilistId: number) => Promise<AniZipMapping | null>;
  anilistOfKitsu: (kitsuId: number) => Promise<number | null>;
  sequels: (anilistId: number) => Promise<{ entries: Array<{ id: number }>; whole: boolean }>;
  kitsuOfAnilist: (anilistId: number) => Promise<number | null>;
};

function catalogBaseKitsuId(metaId: string): Promise<number | null> {
  const direct = parseKitsuId(metaId);
  if (direct != null) return Promise.resolve(direct);
  if (metaId.startsWith("mal:") || metaId.startsWith("anilist:") || metaId.startsWith("anidb:")) {
    return resolveExternalKitsuId(metaId);
  }
  if (/^tt\d+/.test(metaId)) return imdbToKitsu(metaId).catch(() => null);
  const tmdb = /^tmdb:tv:(\d+)/.exec(metaId);
  if (tmdb) return tmdbTvToKitsu(Number(tmdb[1])).catch(() => null);
  return Promise.resolve(null);
}

async function kitsuOfAnilist(anilistId: number): Promise<number | null> {
  const az = await aniZipByAnilist(anilistId, undefined, true).catch(() => null);
  if (typeof az?.mappings?.kitsu_id === "number") return az.mappings.kitsu_id;
  return resolveExternalKitsuId(`anilist:${anilistId}`);
}

/** The provider seasons an AniZip entry names; none for a page without its episodes yet. */
function seasonsOf(az: AniZipMapping | null): number[] {
  return Object.values(az?.episodes ?? {}).flatMap((m) =>
    typeof m.seasonNumber === "number" ? [m.seasonNumber] : [],
  );
}

function lastEpisodeOf(az: AniZipMapping | null, season: number): number {
  return Object.values(az?.episodes ?? {}).reduce(
    (last, m) => (m.seasonNumber === season ? Math.max(last, m.episodeNumber ?? 0) : last),
    0,
  );
}

const DEFAULT_DEPS: TrackerEntryDeps = {
  baseKitsuId: catalogBaseKitsuId,
  azByKitsu: async (kitsuId) => {
    const az =
      (await animeMappingByKitsu(kitsuId).catch(() => null)) ??
      (await aniZipByKitsu(kitsuId, true));
    if (!az && aniZipUnreachable("kitsu", kitsuId)) throw new Error("AniZip unreachable");
    return az;
  },
  azByAnilist: async (anilistId) => {
    const az = await aniZipByAnilist(anilistId, undefined, true);
    if (!az && aniZipUnreachable("anilist", anilistId)) throw new Error("AniZip unreachable");
    return az;
  },
  anilistOfKitsu: (kitsuId) => kitsuToAnilist(kitsuId).catch(() => null),
  sequels: async (anilistId) => {
    // Browser-only AniList client, loaded lazily so this module stays testable.
    const { animeSequels } = await import("@/lib/anilist/relations");
    return animeSequels(anilistId);
  },
  kitsuOfAnilist: (anilistId) => kitsuOfAnilist(anilistId),
};

/**
 * The later entry that holds an episode, and its number there. A season can be
 * two entries, so counting seasons along the franchise names the wrong one: the
 * entries' own episode lists decide. Only a season that none of them lists is
 * counted, over the entries whose episodes are not listed yet, and only when
 * everything could be read.
 */
async function laterEntry(
  baseAz: AniZipMapping | null,
  baseAnilist: number,
  pairs: Array<[number, number]>,
  deps: TrackerEntryDeps,
): Promise<{ anilist: number; episode: number } | null> {
  const [season, episode] = pairs[0];
  const chain = await deps.sequels(baseAnilist);
  let whole = chain.whole;
  const later: Array<{ id: number; az: AniZipMapping | null; seasons: number[] }> = [];
  for (const { id } of chain.entries) {
    try {
      const az = await deps.azByAnilist(id);
      const seasons = seasonsOf(az);
      const number = seasons.length > 0 ? findAnimeEntryNumber(az, [pairs[0]]) : null;
      if (number != null) return { anilist: id, episode: number };
      later.push({ id, az, seasons });
    } catch {
      whole = false;
    }
  }
  if (!whole) return null;

  const listing = later.filter((e) => e.seasons.includes(season));
  if (listing.length > 0) {
    // Just out: its season's last entry does not list it yet.
    const last = listing.reduce((a, b) =>
      lastEpisodeOf(b.az, season) > lastEpisodeOf(a.az, season) ? b : a,
    );
    const end = lastEpisodeOf(last.az, season);
    const number = findAnimeEntryNumber(last.az, [[season, end]]);
    return number != null && episode > end
      ? { anilist: last.id, episode: number + episode - end }
      : null;
  }
  const baseSeasons = seasonsOf(baseAz);
  if (baseSeasons.includes(season)) return null;
  for (const pair of pairs.slice(1)) {
    for (const e of later) {
      const number = e.seasons.length > 0 ? findAnimeEntryNumber(e.az, [pair]) : null;
      if (number != null) return { anilist: e.id, episode: number };
    }
  }
  // An entry without seasons is the first one.
  let count = Math.max(1, ...baseSeasons);
  for (const e of later) {
    if (e.seasons.length > 0) count = Math.max(count, ...e.seasons);
    else if (++count === season) return { anilist: e.id, episode };
  }
  return null;
}

/**
 * Resolve the tracker entry that owns a row's episode. Newly aired
 * sequels/cours publish their AniZip/anime-lists mapping days after the episode,
 * so an IMDb/TMDB row mapped to its parent entry — or a Kitsu entry with no
 * cross-ids — resolves only to the earlier cour.
 *
 * This reproduces the row's own resolution first, then walks the franchise to
 * the cour that aired the requested episode. The result carries the
 * chosen `id` plus the row's `baseId`, so a caller can tell "same entry" from
 * "later cour" and keep a stream-scoped cour as its own priority.
 */
export async function resolveTrackerAnimeEntry(
  metaId: string,
  coords: AnimeEpisodeCoords,
  overrides?: Partial<TrackerEntryDeps>,
): Promise<TrackerAnimeEntry | null> {
  const deps: TrackerEntryDeps = { ...DEFAULT_DEPS, ...overrides };
  const pairs = animeCoordPairs(coords);
  if (pairs.length === 0) return null;

  const baseKitsu = await deps.baseKitsuId(metaId);
  if (baseKitsu == null) return null;
  const baseId = `kitsu:${baseKitsu}`;

  const baseAz = await deps.azByKitsu(baseKitsu).catch(() => undefined);
  if (baseAz === undefined) return null;
  const direct = findAnimeEntryNumber(baseAz, pairs);
  if (direct != null) return { id: baseId, episode: direct, baseId };

  const baseAnilist = await deps.anilistOfKitsu(baseKitsu);
  if (baseAnilist == null) return null;
  const later = await laterEntry(baseAz, baseAnilist, pairs, deps);
  if (!later) return null;
  // AniList keeps the sequel even when no Kitsu/cross mapping exists yet.
  const kitsu = await deps.kitsuOfAnilist(later.anilist);
  const id = kitsu != null ? `kitsu:${kitsu}` : `anilist:${later.anilist}`;
  return { id, episode: later.episode, baseId };
}
