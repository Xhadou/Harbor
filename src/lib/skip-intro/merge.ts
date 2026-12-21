import type { SkipKind, SkipSegment } from "./types";

const MIN_OUTRO_START_FRACTION = 0.5;
const MIN_SEGMENT_SEC = 2;
const MAX_SEGMENT_SEC = 360;
const FILE_END_SLACK_SEC = 1;
/** Credits longer than the cap are trusted only from here on: an open-ended timing from another cut, stretched over a longer file, would take a scene for credits. */
const LONG_CREDITS_START_FRACTION = 0.75;

/** The sources in rank order: the file's titled chapters first, chapters guessed from their shape last. */
export const SKIP_SOURCE_ORDER = [
  "chapters",
  "aniSkip",
  "skipDb",
  "introDb",
  "introDbApp",
  "unnamedChapters",
] as const;
export type SkipSourceName = (typeof SKIP_SOURCE_ORDER)[number];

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
  /**
   * Sources still being asked. Nothing ranked below one is taken: a weaker timing skipped
   * early would be skipped again when the better one came with other times.
   */
  pending?: readonly SkipSourceName[];
};

function fitFile(s: SkipSegment, durationSec: number): SkipSegment | null {
  if (durationSec <= 0) return s;
  if (s.startSec >= durationSec) return null;
  const seg = s.endSec > durationSec ? { ...s, endSec: durationSec } : s;
  const len = seg.endSec - seg.startSec;
  if (len < MIN_SEGMENT_SEC) return null;
  if (seg.kind === "outro" && seg.startSec < durationSec * MIN_OUTRO_START_FRACTION) return null;
  const creditsToEnd =
    seg.kind === "outro" &&
    seg.endSec >= durationSec - FILE_END_SLACK_SEC &&
    seg.startSec >= durationSec * LONG_CREDITS_START_FRACTION;
  if (len > MAX_SEGMENT_SEC && !creditsToEnd) return null;
  return seg;
}

const overlaps = (a: SkipSegment, b: SkipSegment) => a.startSec < b.endSec && a.endSec > b.startSec;
/** A preview after the credits is its own thing: it never takes the credits' place, nor they its. */
const slot = (s: SkipSegment) => (s.preview ? `${s.kind}:preview` : s.kind);

const AGREE_SEC = 5;

/** Two sources timed the same thing: same kind, both ends within a few seconds. */
const agrees = (a: SkipSegment, b: SkipSegment) =>
  a.source !== b.source &&
  slot(a) === slot(b) &&
  Math.abs(a.startSec - b.startSec) <= AGREE_SEC &&
  Math.abs(a.endSec - b.endSec) <= AGREE_SEC;

/**
 * Whether two other sources agree on a different timing while none backs this one. The file's
 * own titled chapters are never outvoted.
 */
function outvoted(s: SkipSegment, all: SkipSegment[]): boolean {
  if (all.some((o) => agrees(s, o))) return false;
  return all.some(
    (o) =>
      o.source !== s.source && slot(o) === slot(s) && all.some((p) => p !== s && agrees(o, p)),
  );
}

/**
 * One intro, recap and credits each, from the highest-ranked source that has one that fits:
 * the file's titled chapters, AniSkip, SkipDB, TheIntroDB, IntroDB.app, then chapters guessed
 * from their shape. Timings from different releases never add up to a second segment, and a
 * source only holds a kind once one of its segments is actually kept. A database's timing that
 * two others contradict together is passed over.
 */
export function mergeSkipSources(sources: SkipSources): SkipSegment[] {
  const { durationSec } = sources;
  // TheIntroDB and IntroDB.app cannot tell a longer cut from the one they were timed on.
  const vetoed = new Set(durationSec > 0 ? (sources.skipDbOutOfRange ?? []) : []);
  const lengthBlind = (list: SkipSegment[] | undefined) =>
    (list ?? []).filter((s) => !vetoed.has(s.kind));
  const fitting = (list: SkipSegment[] | undefined) =>
    (list ?? []).flatMap((s) => fitFile(s, durationSec) ?? []);
  const pending = new Set(sources.pending ?? []);

  const merged: SkipSegment[] = [];
  const add = (s: SkipSegment) => {
    if (merged.some((m) => overlaps(m, s))) return false;
    merged.push(s);
    return true;
  };
  fitting(sources.ads).forEach(add);

  const usable = new Map(
    SKIP_SOURCE_ORDER.map((name) => {
      const raw = sources[name];
      return [
        name,
        fitting(name === "introDb" || name === "introDbApp" ? lengthBlind(raw) : raw),
      ] as const;
    }),
  );
  const all = [...usable.values()].flat();

  const owner = new Map<string, SkipSourceName>();
  for (const name of SKIP_SOURCE_ORDER) {
    if (pending.has(name)) break;
    for (const s of usable.get(name) ?? []) {
      if (name !== "chapters" && outvoted(s, all)) continue;
      const held = owner.get(slot(s));
      if (held != null && held !== name) continue;
      if (add(s)) owner.set(slot(s), name);
    }
  }
  return merged.sort((a, b) => a.startSec - b.startSec);
}
