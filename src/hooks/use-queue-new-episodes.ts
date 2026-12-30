import { useEffect } from "react";
import { useAuth } from "@/lib/auth";
import { isExactRelease, releaseInstant } from "@/lib/episode-release-countdown";
import { localWatched, readContextWatchedSnapshot } from "@/lib/context-watched-state";
import { hidesSharedCw, useProfiles } from "@/lib/profiles";
import { applyQueueShowEpisodes, getQueueShows, queueScope, type QueueShow } from "@/lib/queue";
import { fetchEpisodeList } from "@/lib/series-episodes";
import { useSettings } from "@/lib/settings";
import type { PlayEpisode } from "@/lib/view";

/** Opening the app and coming back from the player both have better things to do first. */
const FIRST_LOOK_MS = 10_000;
const LOOK_EVERY_MS = 5 * 60_000;
const SHOW_EVERY_MS = 30 * 60_000;

const PROFILE_EVENTS = [
  "harbor:active-profile-changed",
  "harbor:nuvio-profile-changed",
  "harbor:nuvio-state-changed",
];

/** The regular episodes that came out after the show was chosen, oldest first. */
export function newEpisodesOf(
  episodes: PlayEpisode[],
  enabledAt: number,
  now: number,
): PlayEpisode[] {
  const enabledOn = new Date(enabledAt).setHours(0, 0, 0, 0);
  const unique = new Map<string, PlayEpisode>();
  for (const episode of episodes) {
    const airDate = episode.airDate ?? "";
    const released = releaseInstant(airDate);
    // A date without a time says nothing about the hour, so the day itself counts.
    const isNew = isExactRelease(airDate) ? released > enabledAt : released >= enabledOn;
    if (!isNew || released > now || episode.season < 1 || episode.episode < 1) continue;
    unique.set(`${episode.season}:${episode.episode}`, episode);
  }
  return [...unique.values()].sort(
    (a, b) =>
      releaseInstant(a.airDate) - releaseInstant(b.airDate) ||
      a.season - b.season ||
      a.episode - b.episode,
  );
}

/** Puts new episodes of the shows chosen for it in the queue, while the app is in use. */
export function useQueueNewEpisodes(): void {
  const { settings } = useSettings();
  const { authKey } = useAuth();
  const { activeProfile, profiles } = useProfiles();
  const privateOnly = hidesSharedCw(settings, activeProfile, profiles);
  const { tmdbKey } = settings;

  useEffect(() => {
    let stopped = false;
    let running = false;

    const lookAt = async (show: QueueShow, owner: string) => {
      const isCurrent = () =>
        !stopped && queueScope() === owner && getQueueShows().some((entry) => entry.id === show.id);
      const now = Date.now();
      if (!isCurrent() || now - show.checkedAt < SHOW_EVERY_MS) return;

      const episodes = await fetchEpisodeList(show.meta, { tmdbKey });
      if (!isCurrent()) return;
      const fresh = newEpisodesOf(episodes, show.enabledAt, now).filter(
        (episode) => !show.handled.includes(`${episode.season}:${episode.episode}`),
      );
      const input = { meta: show.meta, imdbId: show.imdbId };
      const { providers } =
        !privateOnly && fresh.length
          ? await readContextWatchedSnapshot(input, isCurrent)
          : { providers: [] };
      if (!isCurrent()) return;

      const verified: { episode: PlayEpisode; watched: boolean }[] = [];
      for (const episode of fresh) {
        const key = `${episode.season}:${episode.episode}`;
        const local = localWatched({ ...input, episode }, key);
        const elsewhere = providers.some((provider) => provider.watched?.has(key));
        const unsure = providers.some((provider) => provider.watched === null);
        // A tracker that did not answer may know it as watched: ask again next time.
        if (local === undefined && !elsewhere && unsure) continue;
        verified.push({ episode, watched: local ?? elsewhere });
      }
      applyQueueShowEpisodes(owner, show.id, verified, now);
    };

    const look = async () => {
      const owner = queueScope();
      if (stopped || running || document.hidden || !owner) return;
      running = true;
      try {
        // One at a time: they share the metadata caches and never flood an addon.
        for (const show of getQueueShows()) {
          if (stopped || queueScope() !== owner) return;
          await lookAt(show, owner).catch(() => {});
        }
      } finally {
        running = false;
      }
    };

    const tick = () => void look();
    const first = window.setTimeout(tick, FIRST_LOOK_MS);
    const timer = window.setInterval(tick, LOOK_EVERY_MS);
    window.addEventListener("focus", tick);
    for (const event of PROFILE_EVENTS) window.addEventListener(event, tick);
    return () => {
      stopped = true;
      window.clearTimeout(first);
      window.clearInterval(timer);
      window.removeEventListener("focus", tick);
      for (const event of PROFILE_EVENTS) window.removeEventListener(event, tick);
    };
  }, [tmdbKey, privateOnly, authKey]);
}
