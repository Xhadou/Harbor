/** Making room, as StorageRules.swift and StorageRules.kt have it, with the same examples. */

export const DELETE_WATCHED = ["never", "now", "day", "week"] as const;
/** When a download goes by itself after it was watched. */
export type DeleteWatched = (typeof DELETE_WATCHED)[number];

const WAIT: Record<DeleteWatched, number> = {
  never: Number.POSITIVE_INFINITY,
  now: 0,
  day: 86_400_000,
  week: 604_800_000,
};

/** A finished download, as far as making room asks. */
export type SavedFilm = {
  id: string;
  title: string;
  name: string;
  bytes: number;
  /** The profile that saved it; absent for one from before that was written down. */
  savedBy?: string | null;
  /** When this profile was first seen to have watched it, in milliseconds. */
  watchedAt?: number | null;
};

/** The downloads of one film or show. */
export type SavedTitle = {
  id: string;
  name: string;
  bytes: number;
  count: number;
  watched: number;
  items: string[];
};

/** The biggest first. */
export function savedTitles(all: readonly SavedFilm[]): SavedTitle[] {
  const titles = new Map<string, SavedTitle>();
  for (const film of all) {
    const held = titles.get(film.title) ?? {
      id: film.title,
      name: film.name,
      bytes: 0,
      count: 0,
      watched: 0,
      items: [],
    };
    titles.set(film.title, {
      ...held,
      bytes: held.bytes + film.bytes,
      count: held.count + 1,
      watched: held.watched + (film.watchedAt == null ? 0 : 1),
      items: [...held.items, film.id],
    });
  }
  return [...titles.values()].sort((a, b) => b.bytes - a.bytes || (a.id < b.id ? -1 : 1));
}

/** What goes by itself now. Never one that plays, and never one that somebody else saved or that
 * nobody is known to have saved. */
export function dueFilms(
  all: readonly SavedFilm[],
  rule: DeleteWatched,
  profile: string,
  now: number,
  playing: ReadonlySet<string>,
): string[] {
  return all
    .filter(
      (film) =>
        film.savedBy === profile &&
        !playing.has(film.id) &&
        film.watchedAt != null &&
        now - film.watchedAt >= WAIT[rule],
    )
    .map((film) => film.id);
}

/** Whether a download that starts by itself still fits under the viewer's limit for all of them. */
export function fitsLimit(bytes: number, used: number, limitGigabytes: number | null): boolean {
  if (!limitGigabytes || limitGigabytes <= 0) return true;
  return used + Math.max(0, bytes) <= limitGigabytes * 1_000_000_000;
}
