import { useSyncExternalStore } from "react";
import type { Meta } from "@/lib/cinemeta";
import { localCwVersion, subscribeLocalCw } from "@/lib/local-cw";
import { useTmdbImdbId } from "@/lib/providers/tmdb";
import { titleInProgress } from "@/lib/smart-play";

/** Whether the title's Play button is a Resume, kept true as it is played or cleared. */
export function useInProgress(meta: Meta): boolean {
  useSyncExternalStore(subscribeLocalCw, localCwVersion);
  // Its IMDb id may arrive after the card does, and the title be known by it.
  useTmdbImdbId(meta.id);
  return titleInProgress(meta);
}
