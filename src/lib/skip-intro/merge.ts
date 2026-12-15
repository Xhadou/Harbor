import type { SkipKind, SkipSegment } from "./types";

const MIN_OUTRO_START_FRACTION = 0.5;
const MIN_SEGMENT_SEC = 2;
const MAX_SEGMENT_SEC = 360;
const FILE_END_SLACK_SEC = 1;

export type SkipSources = {
  durationSec: number;
  ads?: SkipSegment[];
  /** Chapters the file titles as an intro, recap or credits. */
  chapters?: SkipSegment[];
  aniSkip?: SkipSegment[];
  skipDb?: SkipSegment[];
  introDb?: SkipSegment[];
  introDbApp?: SkipSegment[];
  /** Chapters guessed from their position and length alone. */
  unnamedChapters?: SkipSegment[];
  /** Kinds SkipDB says do not fit this file's length. */
  skipDbOutOfRange?: readonly SkipKind[];
};

function fitFile(s: SkipSegment, durationSec: number): SkipSegment | null {
  if (durationSec <= 0) return s;
  if (s.startSec >= durationSec) return null;
  const seg = s.endSec > durationSec ? { ...s, endSec: durationSec } : s;
  const len = seg.endSec - seg.startSec;
  if (len < MIN_SEGMENT_SEC) return null;
  if (seg.kind === "outro" && seg.startSec < durationSec * MIN_OUTRO_START_FRACTION) return null;
  const creditsToEnd = seg.kind === "outro" && seg.endSec >= durationSec - FILE_END_SLACK_SEC;
  if (len > MAX_SEGMENT_SEC && !creditsToEnd) return null;
  return seg;
}

const overlaps = (a: SkipSegment, b: SkipSegment) => a.startSec < b.endSec && a.endSec > b.startSec;

/**
 * One intro, recap and credits each, from the highest-ranked source that has one that fits:
 * the file's titled chapters, AniSkip, SkipDB, TheIntroDB, IntroDB.app, then chapters guessed
 * from their shape. Timings from different releases never add up to a second segment.
 */
export function mergeSkipSources(sources: SkipSources): SkipSegment[] {
  const { durationSec } = sources;
  // TheIntroDB and IntroDB.app cannot tell a longer cut from the one they were timed on.
  const vetoed = new Set(durationSec > 0 ? (sources.skipDbOutOfRange ?? []) : []);
  const lengthBlind = (list: SkipSegment[] | undefined) =>
    (list ?? []).filter((s) => !vetoed.has(s.kind));
  const fitting = (list: SkipSegment[] | undefined) =>
    (list ?? []).flatMap((s) => fitFile(s, durationSec) ?? []);

  const ranked = [
    sources.chapters,
    sources.aniSkip,
    sources.skipDb,
    lengthBlind(sources.introDb),
    lengthBlind(sources.introDbApp),
    sources.unnamedChapters,
  ].map(fitting);
  const owner = new Map<SkipKind, number>();
  ranked.forEach((list, rank) => {
    for (const s of list) if (!owner.has(s.kind)) owner.set(s.kind, rank);
  });

  const merged: SkipSegment[] = [];
  const add = (s: SkipSegment) => {
    if (!merged.some((m) => overlaps(m, s))) merged.push(s);
  };
  fitting(sources.ads).forEach(add);
  ranked.forEach((list, rank) => {
    for (const s of list) if (owner.get(s.kind) === rank) add(s);
  });
  return merged.sort((a, b) => a.startSec - b.startSec);
}
