import { useEffect, type RefObject } from "react";
import { activeScopedProfileId } from "@/lib/active-profile-id";
import type { PlayerSnapshot } from "@/lib/player/bridge";
import { isLivePlaybackSrc } from "@/lib/player/live-src";
import { getPlaybackPosition, subscribePlaybackClock } from "@/lib/player/playback-clock";
import { realQualityLabel } from "@/lib/player/resolution-label";
import { localEngineStreamRef } from "@/lib/torrent/local-engine";
import { counts } from "@/lib/usage/counted";
import { noteSecondsPlayed, setUsagePlaying } from "@/lib/usage/desk";
import type { PlayerSrc } from "@/lib/view";

/** Between two looks at the clock playback moves by less; more is a jump. */
const JUMP_SEC = 5;

/** Tells the Data usage page whose data comes in now, and how much of it was played. */
export function useUsagePlaying(
  src: PlayerSrc,
  snap: PlayerSnapshot,
  castActiveRef: RefObject<boolean>,
): void {
  const { id, name, poster } = src.meta;
  const live = isLivePlaybackSrc(src);
  const quality = realQualityLabel(snap.videoWidth, snap.videoHeight);
  const { url } = src;

  useEffect(() => {
    setUsagePlaying({
      kind: live ? "live" : "film",
      title: id,
      named: { name: name || src.title, ...(poster ? { poster } : {}) },
      profile: activeScopedProfileId(),
      ...(quality ? { quality } : {}),
      torrent: localEngineStreamRef(url)?.infoHash ?? null,
    });
  }, [live, id, name, src.title, poster, quality, url]);
  useEffect(() => () => setUsagePlaying(null), []);

  useEffect(() => {
    // Through the proxy or the torrent engine it still comes from outside. A saved film doesn't.
    if (!counts(url) && !/^https?:\/\/127\.0\.0\.1[:/]/i.test(url)) return;
    let at = getPlaybackPosition();
    return subscribePlaybackClock(() => {
      const now = getPlaybackPosition();
      const gone = now - at;
      at = now;
      if (gone > 0 && gone < JUMP_SEC && !castActiveRef.current) noteSecondsPlayed(gone);
    });
  }, [url, castActiveRef]);
}
