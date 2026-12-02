/**
 * Volume from a scroll wheel or a trackpad, over the video or the volume control.
 *
 * A trackpad sends a stream of small events per gesture, each with movement on both
 * axes: a sideways swipe still carries a few jittery points of vertical movement. So:
 *
 * - One gesture follows one axis: the one that dominates its first events. Movement on
 *   the other axis is noise and is ignored until the gesture ends (a pause).
 * - Fingers (or the wheel) moving up or right raise the volume; down or left lower it,
 *   whichever way macOS scrolls content ("natural" scrolling reverses the reported deltas;
 *   WebKit says so on each event).
 * - The change is proportional to the distance scrolled, not a fixed step per event,
 *   so a light flick moves a little and a long swipe moves a lot.
 * - While a gesture runs (`active`), its own running value is the truth: the player's
 *   reports of the volume arrive late and would pull it back. Each gesture starts from
 *   the volume the caller passes.
 */

/** Pixels of scrolling for the whole range 0 → 100%. */
export const PX_PER_FULL_RANGE = 420;
/** A gesture ends after this long without an event. */
export const GESTURE_GAP_MS = 180;
/** Movement smaller than this on both axes cannot choose an axis yet. */
const AXIS_DECIDE_PX = 3;
/** How much one event may change the volume, so a wheel with huge steps stays usable. */
const MAX_STEP = 0.1;
const LINE_PX = 16;
const PAGE_PX = 400;

export type WheelSample = {
  deltaX: number;
  deltaY: number;
  /** WheelEvent.deltaMode: 0 pixels, 1 lines, 2 pages. */
  deltaMode: number;
  /** Shift held: a finer step. */
  fine?: boolean;
  /** WebKit's `webkitDirectionInvertedFromDevice`: natural scrolling is on. */
  inverted?: boolean;
  timeStamp: number;
};

type Axis = "x" | "y";

export class WheelVolume {
  private axis: Axis | null = null;
  private pendingX = 0;
  private pendingY = 0;
  private lastAt = -Infinity;
  private value: number | null = null;

  /** True while a gesture is running; the player's own reports are ignored then. */
  active(now: number): boolean {
    return now - this.lastAt < GESTURE_GAP_MS * 3;
  }

  /**
   * Feeds one wheel event. Returns the new volume, or null when the event changes
   * nothing (it only helps decide the axis, or it is noise on the other axis).
   */
  feed(sample: WheelSample, current: number, max: number): number | null {
    const scale = sample.deltaMode === 1 ? LINE_PX : sample.deltaMode === 2 ? PAGE_PX : 1;
    const dx = sample.deltaX * scale;
    const dy = sample.deltaY * scale;
    if (sample.timeStamp - this.lastAt > GESTURE_GAP_MS) {
      this.axis = null;
      this.pendingX = 0;
      this.pendingY = 0;
      this.value = current;
    }
    this.lastAt = sample.timeStamp;
    if (this.value === null) this.value = current;

    let distance: number;
    if (this.axis === null) {
      this.pendingX += dx;
      this.pendingY += dy;
      const ax = Math.abs(this.pendingX);
      const ay = Math.abs(this.pendingY);
      if (Math.max(ax, ay) < AXIS_DECIDE_PX) return null;
      this.axis = ax > ay ? "x" : "y";
      // The movement that chose the axis counts too.
      distance = this.toward(this.pendingX, this.pendingY, sample.inverted);
    } else {
      distance = this.toward(dx, dy, sample.inverted);
    }
    if (distance === 0) return null;

    const perPx = (sample.fine ? 0.25 : 1) / PX_PER_FULL_RANGE;
    const step = Math.max(-MAX_STEP, Math.min(MAX_STEP, distance * perPx));
    const next = Math.max(0, Math.min(max, this.value + step));
    // Whole percents, so the number on screen and the value agree.
    const rounded = Math.round(next * 100) / 100;
    this.value = next;
    return rounded === Math.round(current * 100) / 100 ? null : rounded;
  }

  /** Distance moved toward "louder" on the gesture's axis, in the hand's own direction. */
  private toward(dx: number, dy: number, inverted = false): number {
    if (this.axis === "x") return inverted ? -dx : dx;
    return inverted ? dy : -dy;
  }
}

/** The sample for a DOM wheel event. */
export function wheelSample(event: WheelEvent): WheelSample {
  return {
    deltaX: event.deltaX,
    deltaY: event.deltaY,
    deltaMode: event.deltaMode,
    fine: event.shiftKey,
    inverted: (event as WheelEvent & { webkitDirectionInvertedFromDevice?: boolean })
      .webkitDirectionInvertedFromDevice,
    timeStamp: event.timeStamp,
  };
}
