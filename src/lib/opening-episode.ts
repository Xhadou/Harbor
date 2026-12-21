export type OpeningEpisode = { index: number; episode: number } | null;

/** The row a show opens at: the episode Play offers, else the first one not watched. */
export function openingEpisode<T>(
  episodes: readonly T[],
  read: {
    number: (ep: T) => number;
    isWatched: (ep: T) => boolean;
    isResume: (ep: T) => boolean;
  },
): OpeningEpisode {
  const resume = episodes.findIndex((ep) => read.isResume(ep) && !read.isWatched(ep));
  const index = resume >= 0 ? resume : episodes.findIndex((ep) => !read.isWatched(ep));
  return index < 0 ? null : { index, episode: read.number(episodes[index]) };
}
