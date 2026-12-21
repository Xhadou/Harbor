import type { Meta } from "./cinemeta";
import { localCwEntry } from "./local-cw";
import { isMovieWatchedLocal } from "./movie-watched";
import { tmdbImdbCached } from "./providers/tmdb";
import { lastPlayedEpisode, readResumeEntry } from "./resume";
import { cwFinishedRatio, movieDoneWith, type LibraryItem } from "./stremio";
import type { PlayEpisode } from "./view";
import { isAnimeTitle } from "./watched-threshold";

/** A title is kept under its IMDb id, and most rows open it by its TMDB one. */
function titleIds(meta: Meta): string[] {
  const imdb = tmdbImdbCached(meta.id);
  return imdb && imdb !== meta.id ? [meta.id, imdb] : [meta.id];
}

function lastPlayed(meta: Meta) {
  return titleIds(meta)
    .map((id) => lastPlayedEpisode(id))
    .reduce((best, at) => (at && (!best || at.t > best.t) ? at : best), null);
}

export function smartPlayEpisode(meta: Meta): PlayEpisode | undefined {
  if (meta.type !== "series") return undefined;
  const last = lastPlayed(meta);
  if (last) return { season: last.season, episode: last.episode };
  return { season: 1, episode: 1 };
}

/**
 * Whether a film was left part-way, under any of its ids, here or in the Stremio library
 * (`cloud`): the latest place decides, by the rule that keeps a film in Continue Watching.
 */
export function filmInProgress(ids: readonly string[], cloud?: LibraryItem | null): boolean {
  const places: { at: number; length: number; t: number }[] = [];
  for (const id of ids) {
    const card = localCwEntry(id);
    if (card?.type === "movie") {
      places.push({ at: card.positionMs, length: card.durationMs, t: card.t });
      continue;
    }
    const entry = readResumeEntry(id);
    if (entry)
      places.push({ at: entry.pct ?? entry.ms, length: entry.pct == null ? 0 : 1, t: entry.t });
  }
  if (cloud?.state && cloud.type === "movie") {
    const t = Date.parse(cloud.state.lastWatched ?? String(cloud._mtime ?? ""));
    places.push({
      at: cloud.state.timeOffset ?? 0,
      length: cloud.state.duration ?? 0,
      t: Number.isFinite(t) ? t : 0,
    });
  }
  const last = places
    .filter((place) => place.at > 0)
    .reduce<(typeof places)[number] | null>((best, p) => (best && best.t >= p.t ? best : p), null);
  if (!last) return false;
  const watched = ids.some((id) => isMovieWatchedLocal(id)) || !!cloud?.state?.flaggedWatched;
  return !movieDoneWith({ timeOffset: last.at, flaggedWatched: watched ? 1 : 0 }, last.length, {
    id: ids[0] ?? "",
    isAnime: ids.some((id) => isAnimeTitle(id)),
  });
}

/** Whether Play on a card or a hero carries on from where the title was left. */
export function titleInProgress(meta: Meta): boolean {
  if (meta.type === "movie") return filmInProgress(titleIds(meta));
  if (meta.type !== "series") return false;
  const last = lastPlayed(meta);
  const isAnime = titleIds(meta).some((id) => isAnimeTitle(id));
  return !!last && last.ms > 0 && (last.pct ?? 0) < cwFinishedRatio({ id: meta.id, isAnime });
}
