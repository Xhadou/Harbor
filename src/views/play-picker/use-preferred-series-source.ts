import { useMemo } from "react";
import type { Meta } from "@/lib/cinemeta";
import { readLastSeriesPlayback } from "@/lib/playback-history";
import { readSeasonLock } from "@/lib/season-lock";
import { useSettings } from "@/lib/settings";
import type { PlayEpisode } from "@/lib/view";

/** The source a series is already being watched from. It is part of the source list's cache key, so
 * the picker and anything that fetches ahead of it have to agree on it. */
export function usePreferredSeriesSource(
  meta: Meta,
  episode: PlayEpisode | undefined,
  autoPlay: boolean,
) {
  const { settings } = useSettings();
  const isAnimeMetaId = /^(kitsu|mal|anilist|anidb):/.test(meta.id);
  const seasonLock = settings.seasonSourceLock && (meta.type === "series" || isAnimeMetaId);
  const seasonLockEntry = useMemo(
    () =>
      seasonLock ? readSeasonLock(meta.id, isAnimeMetaId ? null : (episode?.season ?? null)) : null,
    [seasonLock, meta.id, episode?.season, isAnimeMetaId],
  );
  const lastSeriesSource = useMemo(
    () =>
      seasonLockEntry ??
      (settings.keepSourceNextEpisode && autoPlay && (meta.type === "series" || isAnimeMetaId)
        ? readLastSeriesPlayback(meta.id)
        : null),
    [seasonLockEntry, meta.id, meta.type, isAnimeMetaId, settings.keepSourceNextEpisode, autoPlay],
  );
  return { seasonLock, seasonLockEntry, lastSeriesSource };
}
