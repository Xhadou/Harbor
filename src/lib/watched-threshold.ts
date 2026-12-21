import { isDetectedAnime } from "@/lib/anime-detect";
import type { Settings } from "@/lib/settings/types";

export const WATCHED_THRESHOLD_OPTIONS = [50, 55, 60, 65, 70, 75, 80, 85, 90, 95, 100] as const;

/** Players rarely report the very last second, so a pick of 100 is met at 99. */
const HIGHEST_REACHABLE_PCT = 99;
const ANIME_ID = /^(?:kitsu|mal|anilist|anidb):/;

export type WatchedThresholdSettings = Pick<
  Settings,
  "animeWatchedThreshold" | "nonAnimeWatchedThreshold"
>;

// Written by the settings provider while it renders, so code outside React reads the active profile's.
let currentThresholds: WatchedThresholdSettings = {
  animeWatchedThreshold: null,
  nonAnimeWatchedThreshold: null,
};

export function setCurrentWatchedThresholds(settings: WatchedThresholdSettings): void {
  currentThresholds = settings;
}

/** The percentage the viewer picked, or null while each place keeps its own cut-off. */
export function configuredWatchedThreshold(
  settings: WatchedThresholdSettings,
  isAnime: boolean,
): number | null {
  const value = isAnime ? settings.animeWatchedThreshold : settings.nonAnimeWatchedThreshold;
  return typeof value === "number" && Number.isFinite(value)
    ? Math.min(HIGHEST_REACHABLE_PCT, Math.max(50, value))
    : null;
}

/** The viewer's percentage, or the caller's own cut-off `defaultPct` while none is picked. */
export function watchedThreshold(
  settings: WatchedThresholdSettings,
  isAnime: boolean,
  defaultPct: number,
): number {
  return configuredWatchedThreshold(settings, isAnime) ?? defaultPct;
}

/**
 * Whether the anime percentage applies. The player, Continue Watching and the episode list
 * know a title under different ids and hints, so all of them ask here to get one answer.
 */
export function isAnimeTitle(id: string, hint?: boolean): boolean {
  return hint === true || ANIME_ID.test(id) || isDetectedAnime(id);
}

export function watchedThresholdForId(
  id: string,
  isAnime: boolean | undefined,
  defaultPct: number,
): number {
  return configuredWatchedThresholdForId(id, isAnime) ?? defaultPct;
}

/** Whether a position counts as watched. `defaultPct` applies while the viewer has picked nothing. */
export function reachedWatched(
  id: string,
  position: number,
  duration: number,
  defaultPct: number,
  isAnime?: boolean,
): boolean {
  return (
    duration > 0 && position / duration >= watchedThresholdForId(id, isAnime, defaultPct) / 100
  );
}

export function configuredWatchedThresholdForId(id: string, isAnime?: boolean): number | null {
  return configuredWatchedThreshold(currentThresholds, isAnimeTitle(id, isAnime));
}

export function isAnimePlayback(src: {
  meta: { type: string; id: string };
  isAnime?: boolean;
  episode?: { kitsuStreamId?: string } | null;
}): boolean {
  return isAnimeTitle(
    src.meta.id,
    src.meta.type === "anime" || src.isAnime === true || !!src.episode?.kitsuStreamId,
  );
}
