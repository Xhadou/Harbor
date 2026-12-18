import { useEffect, useRef, useState } from "react";
import { StreamPrefetch } from "@/components/stream-prefetch";
import type { Meta } from "@/lib/cinemeta";
import { reopensSavedLink } from "@/lib/player/continue-playback";
import { readActualPlaybackForTarget } from "@/lib/playback-history";
import type { PlayEpisode } from "@/lib/view";

/** Finds a Continue Watching card's sources before it is pressed. A card that will reopen its saved
 * link needs none, so nothing is asked for it. */
export function ContinuePrefetch({
  active,
  delayMs,
  meta,
  resolveEpisode,
}: {
  active: boolean;
  delayMs: number;
  meta: Meta;
  resolveEpisode: () => Promise<PlayEpisode | undefined>;
}) {
  const [target, setTarget] = useState<{ episode: PlayEpisode | undefined } | null>(null);
  const resolve = useRef(resolveEpisode);
  resolve.current = resolveEpisode;

  useEffect(() => {
    if (!active || target) return;
    let cancelled = false;
    const timer = window.setTimeout(() => {
      // The same episode the press would resolve, so both use one cache entry.
      void resolve
        .current()
        .then((episode) => {
          const saved = readActualPlaybackForTarget(meta.id, episode?.season, episode?.episode);
          if (!cancelled && !reopensSavedLink(saved)) setTarget({ episode });
        })
        .catch(() => {});
    }, delayMs);
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
  }, [active, target, delayMs, meta.id]);

  return target ? <StreamPrefetch active delayMs={0} meta={meta} episode={target.episode} /> : null;
}
