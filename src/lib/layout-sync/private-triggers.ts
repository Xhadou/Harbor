import { subscribeInstalled } from "@/lib/addon-store";
import { subscribeCwDismiss } from "@/lib/cw-dismiss";
import { subscribeLocalCw } from "@/lib/local-cw";
import { subscribeManualWatched } from "@/lib/manual-watched";
import { subscribeLibOwners } from "@/lib/profile-library";
import { subscribeWatchedBy } from "@/lib/watched-by";
import { subscribeWatchedFlags } from "@/lib/watched-flag";
import { subscribeWatchlist } from "@/lib/watchlist";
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
  const library = () => privateSchedulers.library(undefined, DELAY_MS);
  // With or without a Stremio login decides what each section holds.
  const onLogin = () => {
    library();
    privateSchedulers.watching(undefined, DELAY_MS);
    privateSchedulers.watched(undefined, DELAY_MS);
  };
  const logins = ["harbor:stremio-session-changed", "harbor:stremio-session-adopted"];
  for (const name of logins) window.addEventListener(name, onLogin);
  // Lists written straight to storage, as when a profile is set up from another one.
  window.addEventListener("harbor:addons-changed", library);
  const stops = [
    subscribeLibOwners(library),
    subscribeWatchlist(library),
    subscribeInstalled(library),
    subscribeLocalCw(() => privateSchedulers.watching(undefined, WATCHING_DELAY_MS)),
    subscribeCwDismiss(() => privateSchedulers.watching(undefined, DELAY_MS)),
    subscribeWatchedFlags(() => privateSchedulers.watched(undefined, DELAY_MS)),
    subscribeManualWatched(() => privateSchedulers.watched(undefined, DELAY_MS)),
    subscribeWatchedBy(() => privateSchedulers.watchedBy(undefined, DELAY_MS)),
  ];
  return () => {
    for (const name of logins) window.removeEventListener(name, onLogin);
    window.removeEventListener("harbor:addons-changed", library);
    for (const stop of stops) stop();
  };
}
