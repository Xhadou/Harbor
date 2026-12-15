import type { SkipSegment } from "./types";

/**
 * The segments skipped during one video's playback, by `kind:start:end`, and where its Up Next
 * card stands. Both outlive the skip pill's remounts and a stream switch on the same episode.
 */
export type SkippedOnce = {
  videoKey: string;
  keys: Set<string>;
  /** Where the Up Next card first showed since it was last armed. */
  upNextShownAtSec?: number | null;
  /** The Up Next countdown started the next episode; it never does twice for one video. */
  upNextFired?: boolean;
  /** Keep watching was pressed; the card stays away even after a stream switch. */
  upNextKept?: boolean;
};

export function skipKey(s: SkipSegment): string {
  return `${s.kind}:${Math.round(s.startSec)}:${Math.round(s.endSec)}`;
}

/** The same set while the video stays the same; a fresh one when it changes. */
export function skippedOnceFor(current: SkippedOnce | null, videoKey: string): SkippedOnce {
  return current && current.videoKey === videoKey ? current : { videoKey, keys: new Set() };
}

/**
 * True the first time a segment comes up for auto-skip; false ever after. A segment of the
 * same kind over the same stretch counts as the same one: a better source arriving late with
 * its own timing of an intro already jumped must not jump it again.
 */
export function claimAutoSkip(state: SkippedOnce, s: SkipSegment): boolean {
  const key = skipKey(s);
  if (state.keys.has(key)) return false;
  for (const k of state.keys) {
    const [kind, start, end] = k.split(":");
    if (kind === s.kind && Number(start) < s.endSec && Number(end) > s.startSec) return false;
  }
  state.keys.add(key);
  return true;
}

export function markSkipped(state: SkippedOnce, s: SkipSegment): void {
  state.keys.add(skipKey(s));
}
