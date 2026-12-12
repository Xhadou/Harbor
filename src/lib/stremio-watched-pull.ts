import { meta as fetchCinemetaMeta } from "@/lib/cinemeta";
import type { LibraryItem } from "@/lib/stremio";
import { decodeWatchedEpisodes } from "@/lib/stremio-watched";
import {
  applyRemoteWatched,
  manualWatchedState,
  remoteWatchedKeys,
  unwatchedAt,
} from "@/lib/manual-watched";
import {
  isMovieWatchedLocal,
  movieWatchedMarkTime,
  setMovieWatchedLocal,
} from "@/lib/movie-watched";
import { detectAnimeForCw, isDetectedAnime } from "@/lib/anime-detect";
import { cloudWatchedIsActiveProfile } from "@/lib/active-profile-id";
import { setWatchedFlag } from "@/lib/watched-flag";

const reconciled = new Set<string>();
const lastPullMtime = new Map<string, number>();

export function resetReconciledStremioWatched(): void {
  reconciled.clear();
  lastPullMtime.clear();
}

if (typeof window !== "undefined") {
  window.addEventListener("harbor:watched-changed", resetReconciledStremioWatched);
}
const ANIME_ID = /^(kitsu|mal|anilist|anidb):/;

function isSeries(i: LibraryItem): boolean {
  return i.type === "series" || i.type === "tv" || i.type === "channel";
}

// Harbor's own progress writes right after a mark carry a later _mtime and may not flag the
// film, so a record has to be this much newer than the mark to count as an unwatch elsewhere.
export const UNWATCH_GRACE_MS = 5 * 60_000;

// A record that carries neither watch count says nothing about whether the film was watched.
function remoteSaysUnwatched(i: LibraryItem): boolean {
  const state = i.state as { flaggedWatched?: unknown; timesWatched?: unknown } | null | undefined;
  if (!state || typeof state !== "object") return false;
  const { flaggedWatched, timesWatched } = state;
  if (typeof flaggedWatched !== "number" && typeof timesWatched !== "number") return false;
  return (flaggedWatched ?? 0) === 0 && (timesWatched ?? 0) === 0;
}

function remoteMtimeMs(i: LibraryItem): number {
  const raw = i._mtime as unknown;
  const mtime = typeof raw === "number" ? raw : Date.parse(String(raw ?? ""));
  return Number.isFinite(mtime) ? mtime : 0;
}

export function reconcileRemoteWatched(items: LibraryItem[]): void {
  // With a separate library, the cloud's marks are the primary's alone.
  if (!cloudWatchedIsActiveProfile()) return;
  for (const i of items) {
    if (i.removed && !i.temp) continue;
    if (ANIME_ID.test(i._id) || i.isAnime === true || isDetectedAnime(i._id)) continue;
    const key = `${i._id}|${String(i._mtime ?? "")}`;
    if (reconciled.has(key)) continue;
    reconciled.add(key);
    if (!isSeries(i)) {
      const remoteWatched = (i.state?.flaggedWatched ?? 0) > 0 || (i.state?.timesWatched ?? 0) > 0;
      if (remoteWatched && !isMovieWatchedLocal(i._id)) {
        setMovieWatchedLocal(i._id, true);
      } else if (remoteSaysUnwatched(i) && isMovieWatchedLocal(i._id)) {
        // Only a record newer than the local mark counts as an unwatch elsewhere; a mark
        // made before times were kept has no time and stays.
        const markedAt = movieWatchedMarkTime(i._id);
        if (markedAt !== undefined && remoteMtimeMs(i) > markedAt + UNWATCH_GRACE_MS) {
          setMovieWatchedLocal(i._id, false);
          // Cards OR the movie set with this flag, so it has to go too.
          setWatchedFlag(i._id, false);
        }
      }
      continue;
    }
    const watched = i.state?.watched;
    if (typeof watched === "string" && watched.length > 0) {
      void applySeries(i._id, watched, remoteMtimeMs(i));
    }
  }
}

async function applySeries(id: string, watched: string, remoteMtime: number): Promise<void> {
  if (!id.startsWith("tt")) return;
  if (!isDetectedAnime(id)) await detectAnimeForCw([{ _id: id, type: "series" }]);
  if (isDetectedAnime(id)) return;
  const full = await fetchCinemetaMeta("series", id).catch(() => null);
  const videos = full?.videos;
  if (!videos?.length) return;
  const keys = await decodeWatchedEpisodes(watched, videos).catch(() => new Set<string>());
  if (keys.size === 0) return;
  const add: Array<{ season: number; episode: number }> = [];
  for (const k of keys) {
    const parts = k.split(":");
    const season = Number(parts[0]);
    const episode = Number(parts[1]);
    if (!Number.isInteger(season) || !Number.isInteger(episode)) continue;
    const st = manualWatchedState(id, season, episode);
    if (st === undefined) add.push({ season, episode });
    else if (st === false && remoteMtime > (unwatchedAt(id, season, episode) ?? 0)) {
      add.push({ season, episode });
    }
  }
  const unset: Array<{ season: number; episode: number }> = [];
  const canUnset = remoteMtime > (lastPullMtime.get(id) ?? 0);
  if (canUnset) {
    for (const rk of remoteWatchedKeys(id)) {
      if (keys.has(rk)) continue;
      const parts = rk.split(":");
      const season = Number(parts[0]);
      const episode = Number(parts[1]);
      if (!Number.isInteger(season) || !Number.isInteger(episode)) continue;
      if (manualWatchedState(id, season, episode) === true) unset.push({ season, episode });
    }
  }
  applyRemoteWatched(id, add, unset);
  if (canUnset) lastPullMtime.set(id, remoteMtime);
}
