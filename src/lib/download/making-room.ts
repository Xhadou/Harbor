import { activeScopedProfileId } from "@/lib/active-profile-id";
import { localWatched } from "@/lib/context-watched-state";
import { dueFilms, fitsLimit, type SavedFilm } from "@/lib/usage/storage-rules";
import {
  downloadsSnapshot,
  markDownloadsWatched,
  runDownloadBatch,
  type DownloadBatchResult,
  type DownloadItem,
} from "./downloads-store";
import { deleteWatchedRule, downloadsLimitGb } from "./storage-prefs";

const samePath = (a: string, b: string) => a.replace(/\\/g, "/") === b.replace(/\\/g, "/");

/** The files the player holds open; an address is none. */
export function filesPlaying(url: string | null | undefined): string[] {
  return url && !/^(https?:|blob:|data:)/i.test(url) ? [url] : [];
}

const bytesOf = (item: DownloadItem) =>
  item.status === "done"
    ? (item.totalBytes ?? item.receivedBytes)
    : Math.max(item.receivedBytes, item.status === "downloading" ? (item.totalBytes ?? 0) : 0);

/** Whether the open profile has watched it: its own mark. */
export function watchedByMe(item: DownloadItem): boolean {
  const series = item.season != null && item.episode != null;
  return (
    localWatched(
      {
        meta: { id: item.metaId, name: item.title, type: series ? "series" : "movie" },
        ...(series ? { episode: { season: item.season!, episode: item.episode! } } : {}),
      },
      series ? `${item.season}:${item.episode}` : "movie",
    ) === true
  );
}

/** The finished downloads, as the rules for making room see them. */
export function savedFilms(now = Date.now()): SavedFilm[] {
  const profile = activeScopedProfileId();
  return downloadsSnapshot()
    .filter((item) => item.status === "done")
    .map((item) => ({
      id: item.id,
      title: item.metaId,
      name: item.title,
      bytes: bytesOf(item),
      savedBy: item.savedBy,
      watchedAt: watchedByMe(item) ? (item.savedBy === profile && item.watchedAt) || now : null,
    }));
}

/** Writes down since when the open profile's own downloads are watched. The waiting starts there. */
export function noteWatched(now = Date.now()): void {
  const profile = activeScopedProfileId();
  const marks = new Map<string, number | undefined>();
  for (const item of downloadsSnapshot()) {
    if (item.savedBy !== profile || item.status !== "done") continue;
    marks.set(item.id, watchedByMe(item) ? (item.watchedAt ?? now) : undefined);
  }
  markDownloadsWatched(marks);
}

export function playingIds(url: string | null | undefined): Set<string> {
  const files = filesPlaying(url);
  return new Set(
    downloadsSnapshot()
      .filter((item) => files.some((file) => samePath(file, item.path)))
      .map((item) => item.id),
  );
}

const sweeping = { now: false };

/** Deletes what the open profile's rule says has waited long enough. */
export async function sweepWatched(playingUrl: () => string | null | undefined): Promise<void> {
  if (sweeping.now) return;
  sweeping.now = true;
  try {
    noteWatched();
    const profile = activeScopedProfileId();
    const rule = deleteWatchedRule(profile);
    if (rule === "never") return;
    const due = dueFilms(savedFilms(), rule, profile, Date.now(), playingIds(playingUrl()));
    if (due.length > 0) await removeDownloads(due, playingUrl, profile);
  } finally {
    sweeping.now = false;
  }
}

/** One that the player opens meanwhile stays, and so does the rest once the profile changes. */
export function removeDownloads(
  ids: string[],
  playingUrl: () => string | null | undefined,
  profile = activeScopedProfileId(),
): Promise<DownloadBatchResult> {
  return runDownloadBatch(ids, "delete", {
    protectedPaths: () => filesPlaying(playingUrl()),
    isValid: () => activeScopedProfileId() === profile,
  });
}

/** What the open profile has watched and may delete by hand: not what somebody else saved. */
export function watchedToDelete(films: readonly SavedFilm[], playing: ReadonlySet<string>) {
  const profile = activeScopedProfileId();
  return films.filter(
    (film) =>
      film.watchedAt != null &&
      !playing.has(film.id) &&
      (film.savedBy == null || film.savedBy === profile),
  );
}

/** Whether a download that starts by itself still fits under the limit for all of them. */
export function automaticDownloadFits(bytes: number | null | undefined): boolean {
  const used = downloadsSnapshot().reduce((sum, item) => sum + bytesOf(item), 0);
  const limit = downloadsLimitGb();
  // Of unknown size: it waits once nothing is left at all.
  return fitsLimit(Math.max(1, bytes ?? 0), used, limit);
}

export const LIMIT_REACHED = "Automatic downloads wait: the limit for downloads is reached.";

/** Whether somebody else is known to have saved one of these. */
export function savedByOthers(ids: readonly string[]): boolean {
  const profile = activeScopedProfileId();
  return downloadsSnapshot().some(
    (item) => ids.includes(item.id) && item.savedBy != null && item.savedBy !== profile,
  );
}
