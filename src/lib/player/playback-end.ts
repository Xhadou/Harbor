import type { PlayerSnapshot } from "./bridge";

const END_RATIO = 0.85;

export function isNaturalEnd(snap: PlayerSnapshot, positionSec: number): boolean {
  if (snap.status !== "ended") return false;
  if (!Number.isFinite(snap.durationSec) || snap.durationSec <= 0) return true;
  return positionSec / snap.durationSec >= END_RATIO;
}

export function isTruncatedEnd(snap: PlayerSnapshot, positionSec: number): boolean {
  return snap.status === "ended" && !isNaturalEnd(snap, positionSec);
}

/**
 * Whether playback is over for this session: past the cut-off, or ended by itself. Every save
 * made on the way out must share this rule, or closing right after an episode ends brings back
 * the resume point the autosave cleared.
 */
export function isPlaybackFinished(
  snap: PlayerSnapshot,
  positionSec: number,
  finishRatio: number,
): boolean {
  if (snap.durationSec > 0 && positionSec / snap.durationSec >= finishRatio) return true;
  return isNaturalEnd(snap, positionSec);
}
