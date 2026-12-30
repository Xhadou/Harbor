import { useEffect, useRef } from "react";
import { subscribeManualWatched } from "@/lib/manual-watched";
import { subscribeMovieWatched } from "@/lib/movie-watched";
import { sweepWatched } from "@/lib/download/making-room";

const AFTER_LAUNCH_MS = 30_000;
const AFTER_CHANGE_MS = 3_000;
const EVERY_MS = 60 * 60 * 1000;

/** Deletes watched downloads by the open profile's rule: after launch, after something was
 * watched, after the player closed, and once an hour for the rules that wait. */
export function useMakingRoom(playerUrl: string | null): void {
  const url = useRef(playerUrl);
  url.current = playerUrl;
  const sweep = useRef(() => void sweepWatched(() => url.current).catch(() => {})).current;

  useEffect(() => {
    let soon = window.setTimeout(sweep, AFTER_LAUNCH_MS);
    const later = () => {
      window.clearTimeout(soon);
      soon = window.setTimeout(sweep, AFTER_CHANGE_MS);
    };
    const hourly = window.setInterval(sweep, EVERY_MS);
    const offs = [subscribeManualWatched(later), subscribeMovieWatched(later)];
    window.addEventListener("harbor:active-profile-changed", later);
    return () => {
      window.clearTimeout(soon);
      window.clearInterval(hourly);
      offs.forEach((off) => off());
      window.removeEventListener("harbor:active-profile-changed", later);
    };
  }, [sweep]);

  const opened = useRef(false);
  useEffect(() => {
    if (playerUrl) {
      opened.current = true;
      return;
    }
    if (!opened.current) return;
    const closed = window.setTimeout(sweep, AFTER_CHANGE_MS);
    return () => window.clearTimeout(closed);
  }, [playerUrl, sweep]);
}
