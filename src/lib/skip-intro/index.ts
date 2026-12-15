import { useCallback, useEffect, useMemo, useState } from "react";
import type { Meta } from "../cinemeta";
import type { Chapter } from "../player/bridge";
import type { PlayEpisode, PlayerStreamRef } from "../view";
import { animeIdentityEligible, resolveAnimeIdentity } from "../streams/anime-identity";
import { fetchAdSegments } from "./adcorpus";
import { fingerprint } from "./fingerprint";
import { fetchAniSkipSegments, kitsuToMal } from "./aniskip";
import { splitChapterSegments } from "./chapters";
import { fetchIntroDbAppSegments } from "./introdb-app";
import { mergeSkipSources, type SkipSourceName } from "./merge";
import { fetchSkipDbSegments, type SkipDbResult } from "./skipdb";
import {
  fetchIntroDbSegments,
  readTheIntroDbKey,
  setTheIntroDbApiKey,
  theIntroDbKeyKnown,
} from "./theintrodb";
import type { SkipSegment } from "./types";
import { getLocalCache } from "../simkl/activities";
import { useSettings } from "../settings";
import { loadStoredSettings } from "../settings/load";

export type { SkipSegment, SkipKind, SkipSource } from "./types";

const NO_SKIPDB: SkipDbResult = { segments: [], outOfRange: [] };
/**
 * How long the sources below one still being asked wait for it. A hung request must not
 * hold every skip back for safe-fetch's 30 s; after this its answer still merges when it comes.
 */
const SOURCE_WAIT_MS = 8_000;

type AskedSource = Exclude<SkipSourceName, "chapters" | "unnamedChapters">;
const ALL_SETTLED: Record<AskedSource, boolean> = {
  aniSkip: true,
  skipDb: true,
  introDb: true,
  introDbApp: true,
};

/**
 * Which of the asked sources have answered, failed, been found not to apply, or run past
 * their wait. `start` marks one as being asked and returns the `done` to call however the
 * ask ends; its cleanup marks it settled too, since the next ask restarts it.
 */
function useSettledSources() {
  const [settled, setSettled] = useState(ALL_SETTLED);
  const start = useCallback((name: AskedSource) => {
    const mark = (value: boolean) =>
      setSettled((prev) => (prev[name] === value ? prev : { ...prev, [name]: value }));
    mark(false);
    const timer = window.setTimeout(() => mark(true), SOURCE_WAIT_MS);
    return () => {
      window.clearTimeout(timer);
      mark(true);
    };
  }, []);
  const pending = useMemo(
    () => (Object.keys(settled) as AskedSource[]).filter((name) => !settled[name]),
    [settled],
  );
  return { start, pending };
}

function parseKitsuId(id: string): number | null {
  if (!id.startsWith("kitsu:")) return null;
  const n = parseInt(id.slice("kitsu:".length).split(":")[0], 10);
  return Number.isFinite(n) ? n : null;
}

function resolveAnimeToExternalId(metaId: string): string | null {
  if (!metaId.startsWith("kitsu:")) return null;
  const kitsuStr = metaId.slice("kitsu:".length).split(":")[0];
  try {
    const cache = getLocalCache();
    if (!cache) return null;
    const simklId = cache.kitsuToSimkl[kitsuStr];
    if (simklId == null) return null;
    const imdbEntry = Object.entries(cache.imdbToSimkl).find(([, sid]) => sid === simklId);
    if (imdbEntry) return imdbEntry[0];
    const tmdbEntry = Object.entries(cache.tmdbToSimkl).find(([, sid]) => sid === simklId);
    if (tmdbEntry) {
      const tmdbKey = tmdbEntry[0];
      if (tmdbKey.startsWith("movie:")) return `tmdb:movie:${tmdbKey.slice("movie:".length)}`;
      if (tmdbKey.startsWith("tv:")) return `tmdb:tv:${tmdbKey.slice("tv:".length)}`;
    }
  } catch (e) {
    console.error("Failed to resolve anime ID to external ID", e);
  }
  return null;
}

export function useSkipSegments(
  meta: Meta,
  episode: PlayEpisode | undefined,
  chapters: Chapter[],
  durationSec: number,
  adSegments: SkipSegment[] = [],
): SkipSegment[] {
  const [aniSkip, setAniSkip] = useState<SkipSegment[]>([]);
  const [introDb, setIntroDb] = useState<SkipSegment[]>([]);
  const [skipDb, setSkipDb] = useState<SkipDbResult>(NO_SKIPDB);
  const [introDbApp, setIntroDbApp] = useState<SkipSegment[]>([]);
  const { settings } = useSettings();
  const theIntroDbKey = readTheIntroDbKey(settings);
  const resolvedExternalId = useMemo(() => resolveAnimeToExternalId(meta.id), [meta.id]);
  const kitsuId = parseKitsuId(meta.id);
  const epNum = episode?.episode;
  // AniSkip answers to MAL ids, which only a kitsu entry reaches. A tt-opened anime already
  // resolves to its entry through AniZip when streams are requested, so reuse that answer
  // rather than leaving every IMDb-opened anime without skip times.
  const coords = useMemo(
    () => ({
      season: episode?.season ?? null,
      episode: episode?.episode ?? null,
      imdbSeason: episode?.imdbSeason ?? null,
      imdbEpisode: episode?.imdbEpisode ?? null,
    }),
    [episode?.season, episode?.episode, episode?.imdbSeason, episode?.imdbEpisode],
  );
  const episodeImdbId = episode?.imdbId ?? null;
  const [mapped, setMapped] = useState<{ kitsuId: number; number: number } | null>(null);
  const { start, pending } = useSettledSources();
  useEffect(() => {
    setMapped(null);
    if (kitsuId != null || !animeIdentityEligible(meta.id, episode)) return;
    // AniSkip is being asked from the moment the anime's identity is looked up.
    const done = start("aniSkip");
    let cancelled = false;
    resolveAnimeIdentity(meta.id, episodeImdbId, coords)
      .then((identity) => {
        if (cancelled) return;
        if (identity) setMapped({ kitsuId: identity.kitsuId, number: identity.number });
        else done();
      })
      .catch(() => {
        if (!cancelled) done();
      });
    return () => {
      cancelled = true;
      done();
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [meta.id, kitsuId, episodeImdbId, coords, start]);
  const aniSkipKitsuId = kitsuId ?? mapped?.kitsuId ?? null;
  const aniSkipEpisode = kitsuId != null ? epNum : mapped?.number;
  const introSeason = episode?.imdbSeason ?? episode?.season;
  const introEpisode = episode?.imdbEpisode ?? episode?.episode;
  const introDbId =
    meta.id.startsWith("tt") || meta.id.startsWith("tmdb:")
      ? meta.id
      : episode?.imdbId && episode.imdbId.startsWith("tt")
        ? episode.imdbId
        : resolvedExternalId || meta.id;
  const skipImdbId = meta.id.startsWith("tt")
    ? meta.id
    : episode?.imdbId && episode.imdbId.startsWith("tt")
      ? episode.imdbId
      : resolvedExternalId && resolvedExternalId.startsWith("tt")
        ? resolvedExternalId
        : null;

  useEffect(() => {
    setTheIntroDbApiKey(theIntroDbKey);
  }, [theIntroDbKey]);

  useEffect(() => {
    setAniSkip([]);
    if (aniSkipKitsuId == null || aniSkipEpisode == null || durationSec <= 0) return;
    const done = start("aniSkip");
    let cancelled = false;
    (async () => {
      const malId = await kitsuToMal(aniSkipKitsuId);
      if (cancelled || malId == null) return;
      const segs = await fetchAniSkipSegments(malId, aniSkipEpisode, durationSec);
      if (cancelled) return;
      setAniSkip(segs);
    })()
      .catch(() => {})
      .finally(() => {
        if (!cancelled) done();
      });
    return () => {
      cancelled = true;
      done();
    };
  }, [aniSkipKitsuId, aniSkipEpisode, durationSec, start]);

  useEffect(() => {
    setIntroDb([]);
    if (durationSec <= 0) return;
    if (!introDbId.startsWith("tmdb:") && !introDbId.startsWith("tt")) return;
    const done = start("introDb");
    let cancelled = false;
    const ep =
      introSeason != null && introEpisode != null
        ? { season: introSeason, episode: introEpisode }
        : undefined;
    fetchIntroDbSegments(introDbId, ep, durationSec)
      .then((segs) => {
        if (!cancelled) setIntroDb(segs);
      })
      .catch(() => {})
      .finally(() => {
        if (!cancelled) done();
      });
    return () => {
      cancelled = true;
      done();
    };
  }, [introDbId, introSeason, introEpisode, durationSec, theIntroDbKey, start]);

  useEffect(() => {
    setSkipDb(NO_SKIPDB);
    if (!skipImdbId || durationSec <= 0) return;
    const done = start("skipDb");
    let cancelled = false;
    const ep =
      introSeason != null && introEpisode != null
        ? { season: introSeason, episode: introEpisode }
        : undefined;
    fetchSkipDbSegments(skipImdbId, ep, durationSec)
      .then((segs) => {
        if (!cancelled) setSkipDb(segs);
      })
      .catch(() => {})
      .finally(() => {
        if (!cancelled) done();
      });
    return () => {
      cancelled = true;
      done();
    };
  }, [skipImdbId, introSeason, introEpisode, durationSec, start]);

  useEffect(() => {
    setIntroDbApp([]);
    if (!skipImdbId || introSeason == null || introEpisode == null) return;
    const done = start("introDbApp");
    let cancelled = false;
    fetchIntroDbAppSegments(skipImdbId, { season: introSeason, episode: introEpisode })
      .then((segs) => {
        if (!cancelled) setIntroDbApp(segs);
      })
      .catch(() => {})
      .finally(() => {
        if (!cancelled) done();
      });
    return () => {
      cancelled = true;
      done();
    };
  }, [skipImdbId, introSeason, introEpisode, start]);

  const fromChapters = useMemo(
    () => splitChapterSegments(chapters, durationSec),
    [chapters, durationSec],
  );

  return useMemo(
    () =>
      mergeSkipSources({
        durationSec,
        ads: adSegments,
        chapters: fromChapters.titled,
        aniSkip,
        skipDb: skipDb.segments,
        introDb,
        introDbApp,
        unnamedChapters: fromChapters.unnamed,
        skipDbOutOfRange: skipDb.outOfRange,
        pending,
      }),
    [aniSkip, skipDb, introDb, introDbApp, fromChapters, durationSec, adSegments, pending],
  );
}

/**
 * A prefetch can come before any player has passed TheIntroDB's key in; without it the
 * answer would be fetched keyless and thrown away once the player set the key.
 */
function ensureTheIntroDbKey(): void {
  if (theIntroDbKeyKnown()) return;
  try {
    setTheIntroDbApiKey(readTheIntroDbKey(loadStoredSettings()));
  } catch {
    // No stored settings to read: ask without a key, as before.
  }
}

export function useAdSegments(
  metaId: string,
  imdbId: string | null,
  streamRef: PlayerStreamRef | undefined,
  url: string,
  enabled: boolean,
): SkipSegment[] {
  const [segs, setSegs] = useState<SkipSegment[]>([]);
  const fp = useMemo(
    () => fingerprint(metaId, imdbId, streamRef, url),
    [metaId, imdbId, streamRef, url],
  );
  useEffect(() => {
    setSegs([]);
    if (!enabled) return;
    let cancelled = false;
    fetchAdSegments(fp.content, fp.source, true)
      .then((s) => {
        if (!cancelled) setSegs(s);
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [enabled, fp.content, fp.source]);
  return segs;
}

export function activeSegment(segments: SkipSegment[], positionSec: number): SkipSegment | null {
  for (const s of segments) {
    if (positionSec >= s.startSec && positionSec < s.endSec - 0.75) return s;
  }
  return null;
}

export function prefetchSegments(meta: Meta, episode?: PlayEpisode): void {
  ensureTheIntroDbKey();
  const kitsuId = parseKitsuId(meta.id);
  const epNum = episode?.episode;

  if (kitsuId != null && epNum != null) {
    kitsuToMal(kitsuId)
      .then((malId) => {
        if (malId != null) return fetchAniSkipSegments(malId, epNum, 0);
      })
      .catch(() => {});
  } else if (animeIdentityEligible(meta.id, episode)) {
    resolveAnimeIdentity(meta.id, episode?.imdbId ?? null, episode)
      .then((identity) =>
        identity
          ? kitsuToMal(identity.kitsuId).then((malId) =>
              malId == null ? undefined : fetchAniSkipSegments(malId, identity.number, 0),
            )
          : undefined,
      )
      .catch(() => {});
  }

  const resolvedExternalId = resolveAnimeToExternalId(meta.id);
  const introDbId =
    meta.id.startsWith("tt") || meta.id.startsWith("tmdb:")
      ? meta.id
      : episode?.imdbId && episode.imdbId.startsWith("tt")
        ? episode.imdbId
        : resolvedExternalId || meta.id;

  if (introDbId.startsWith("tmdb:") || introDbId.startsWith("tt")) {
    const introSeason = episode?.imdbSeason ?? episode?.season;
    const introEpisode = episode?.imdbEpisode ?? episode?.episode;
    const ep =
      introSeason != null && introEpisode != null
        ? { season: introSeason, episode: introEpisode }
        : undefined;
    fetchIntroDbSegments(introDbId, ep, 0).catch(() => {});
    const tt = meta.id.startsWith("tt")
      ? meta.id
      : episode?.imdbId && episode.imdbId.startsWith("tt")
        ? episode.imdbId
        : resolvedExternalId && resolvedExternalId.startsWith("tt")
          ? resolvedExternalId
          : null;
    if (tt && ep) fetchIntroDbAppSegments(tt, ep).catch(() => {});
  }
}
