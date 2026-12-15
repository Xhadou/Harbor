import type { SkipSegment } from "@/lib/skip-intro/types";

/** Shorter files are trailers and stubs; they never offer a next episode. */
const STUB_MAX_SEC = 150;
/** Credits timed into the first half of a file are a wrong timing, not credits. */
const MIN_CREDITS_START_FRACTION = 0.5;
/** With auto-skip credits on, the viewer asked for them to go: only a moment to say Keep watching. */
const AUTO_SKIP_COUNTDOWN_SEC = 5;
/** Further past the mark than this when the card first shows, it came by a seek or a resume. */
const LATE_ARRIVAL_SEC = 2;

export type UpNextPlan = {
  /** The second the card comes up at. */
  showAtSec: number;
  /** Seconds the card counts before it starts the next episode; null when auto-play is off. */
  countdownSec: number | null;
  /** True when the card comes up at a real credits start rather than at the lead. */
  atCredits: boolean;
};

export function nextEpisodeLead(setting: number, durationSec: number): number {
  if (setting === 0) return 0;
  if (setting > 0) return setting;
  return Math.min(45, Math.max(15, Math.round(durationSec * 0.04)));
}

/** When the Up Next card comes up and how long it counts, or null when there is no card. */
export function upNextPlan(p: {
  segments: SkipSegment[];
  durationSec: number;
  leadSec: number;
  hasNext: boolean;
  autoPlay: boolean;
  autoSkipOutro: boolean;
}): UpNextPlan | null {
  const { durationSec, leadSec } = p;
  if (!p.hasNext || leadSec <= 0 || durationSec < STUB_MAX_SEC) return null;
  const leadMark = durationSec - leadSec;
  const credits = p.segments.find(
    (s) =>
      s.kind === "outro" &&
      s.startSec >= durationSec * MIN_CREDITS_START_FRACTION &&
      s.startSec < leadMark,
  );
  const showAtSec = credits ? credits.startSec : Math.max(0, leadMark);
  const atCredits = credits != null;
  if (!p.autoPlay) return { showAtSec, countdownSec: null, atCredits };
  const full = Math.min(leadSec, durationSec - showAtSec);
  const countdownSec =
    atCredits && p.autoSkipOutro ? Math.min(AUTO_SKIP_COUNTDOWN_SEC, full) : full;
  return { showAtSec, countdownSec, atCredits };
}

/** Seconds until the card starts the next episode; null when it has no countdown. */
export function upNextSecondsLeft(
  plan: UpNextPlan,
  positionSec: number,
  durationSec: number,
): number | null {
  if (plan.countdownSec == null) return null;
  return Math.max(
    0,
    Math.min(plan.countdownSec - (positionSec - plan.showAtSec), durationSec - positionSec),
  );
}

/**
 * The plan counted from where the card first showed, when a seek or a resume landed past its
 * mark. Counted from the mark, a seek into the credits would start the next episode at once.
 */
export function upNextFrom(plan: UpNextPlan, firstShownSec: number): UpNextPlan {
  return firstShownSec > plan.showAtSec + LATE_ARRIVAL_SEC
    ? { ...plan, showAtSec: firstShownSec }
    : plan;
}
