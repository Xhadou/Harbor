import { subscribeCwDismiss } from "@/lib/cw-dismiss";
import { subscribeLocalCw } from "@/lib/local-cw";
import { subscribeManualWatched } from "@/lib/manual-watched";
import { subscribeLibOwners } from "@/lib/profile-library";
import { subscribeWatchedBy } from "@/lib/watched-by";
import { subscribeWatchedFlags } from "@/lib/watched-flag";
import { privateSchedulers } from "./private-sections";

// Playback saves its position every few seconds; the seal waits for it to stop.
const WATCHING_DELAY_MS = 15_000;
const DELAY_MS = 3_000;

/**
 * Reseals a profile's sealed sections when one of its stores changes. Kept apart from
 * private-sections.ts because these stores import the settings module; only the sync
 * runner imports this file. Returns a stop.
 */
export function startPrivateTriggers(): () => void {
  const stops = [
    subscribeLibOwners(() => privateSchedulers.library(undefined, DELAY_MS)),
    subscribeLocalCw(() => privateSchedulers.watching(undefined, WATCHING_DELAY_MS)),
    subscribeCwDismiss(() => privateSchedulers.watching(undefined, DELAY_MS)),
    subscribeWatchedFlags(() => privateSchedulers.watched(undefined, DELAY_MS)),
    subscribeManualWatched(() => privateSchedulers.watched(undefined, DELAY_MS)),
    subscribeWatchedBy(() => privateSchedulers.watchedBy(undefined, DELAY_MS)),
  ];
  return () => {
    for (const stop of stops) stop();
  };
}
