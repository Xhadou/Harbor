// The page opens into the film: its bar runs out as a line of light, parts, and takes the two halves of the page
// along. The Mac's LoafOpening is the same.

/** How long all of it takes, in seconds. */
export const LOAF_OPENS = 1.65;
/** The line is on its way out before it parts. */
const LINE = 0.42;
const PARTS = 0.2;
const share = (v: number) => Math.min(1, Math.max(0, v));

/** How far a half is on its way out, `t` seconds after the film came: slow to let go, quick through the middle, soft at the end. */
export function loafAway(t: number): number {
  const s = share((t - PARTS) / (LOAF_OPENS - PARTS));
  return s < 0.42 ? 0.42 * (s / 0.42) ** 2.6 : 1 - 0.58 * ((1 - s) / 0.58) ** 2.6;
}

/** How much of its width the line has, from the bar's `from` on, and how bright it is. */
export function loafEdge(t: number, from: number): { wide: number; seen: number } {
  const run = share(t / LINE);
  const eased = run < 0.5 ? 4 * run ** 3 : 1 - (2 - 2 * run) ** 3 / 2;
  const s = t / LOAF_OPENS;
  const seen =
    s < 0.08 ? share(s / 0.08) : s < 0.35 ? 1 : s < 0.75 ? 1 - (0.75 * (s - 0.35)) / 0.4 : 0.25;
  return { wide: from + (1 - from) * eased, seen };
}
