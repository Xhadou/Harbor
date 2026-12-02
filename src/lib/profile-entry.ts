// Entering the app as a profile. One move of the camera, in the dark: the window goes
// black round the chosen avatar as it comes to the middle; thin strands of light in the
// avatar's own colours shoot up and down out of it; the camera pushes in, the avatar gives
// way to the light, and the strands spread and streak past on either side; at the hit the
// frame flashes, the black lifts, and the app is there with the last strands crossing it.
// The profile switch itself is made while the window is black. Choosing on "Who's
// watching?" plays all of it; a switch from the account menu or Settings plays a shorter cut.
//
// This file is the arithmetic only: when things happen and what the camera is doing at
// any moment. lib/profile-entry-light draws the light from it (in a worker, so nothing
// seen waits on the page, which is busy drawing the new profile's Home meanwhile), and
// components/profile-entry-stage puts it on screen.

export type EntryVariant = "launch" | "switch";

export type EntryProfile = {
  id: string;
  name: string;
  avatar?: string | null;
  color?: string;
  /** Drawn on the colour when there is no picture and the profile shows letters instead. */
  initials?: string;
};

export type EntryRequest = {
  variant: EntryVariant;
  profile: EntryProfile;
  /** Where the profile's avatar is on screen now. Without it the avatar comes up in the middle. */
  origin?: { left: number; top: number; width: number; height: number } | null;
  /** The avatar's picture as it is on screen, if it is: its colours become the light's. */
  picture?: HTMLImageElement | null;
  /** A layer the entry starts over (the picker). Hidden once the window is black. */
  under?: HTMLElement | null;
  /** Makes the switch. Called while the window is black. */
  commit: () => void;
  /** The window is black: what was under it can go. */
  onCovered?: () => void;
};

/** Times in milliseconds from the press. */
export type EntryTimeline = {
  /** The avatar comes up in the middle (a switch, which has no avatar on screen to start from). */
  appear: number;
  /** The avatar travels from where it was to the middle of the window. */
  gather: number;
  /** The camera pushes into the avatar. Ends at `fillAt`. */
  rush: number;
  /** The hit: the avatar would fill the window, and the camera is among the strands. */
  fillAt: number;
  /** The window is fully black by now, from the press. */
  coverIn: number;
  commitAt: number;
  /** The strands fly past for this long from `fillAt`, and the black lifts under them. */
  flight: number;
  /** The native sidebar and buttons come back. */
  uncoverAt: number;
  endAt: number;
};

function timeline(t: {
  appear: number;
  gather: number;
  rush: number;
  coverIn: number;
  flight: number;
}): EntryTimeline {
  const fillAt = t.appear + t.gather + t.rush;
  return {
    appear: t.appear,
    gather: t.gather,
    rush: t.rush,
    fillAt,
    coverIn: t.coverIn,
    // As soon as the black is whole: the new profile's pages get the rest of the push to draw.
    commitAt: t.coverIn + 20,
    flight: t.flight,
    uncoverAt: fillAt + Math.round(t.flight * 0.35),
    endAt: fillAt + t.flight,
  };
}

export const ENTRY_TIMELINES: Record<EntryVariant, EntryTimeline> = {
  launch: timeline({ appear: 0, gather: 460, rush: 900, coverIn: 440, flight: 1150 }),
  switch: timeline({ appear: 200, gather: 0, rush: 560, coverIn: 300, flight: 700 }),
};

// ---------------------------------------------------------------------------------------
// Colour

const FALLBACK_COLOR = "#60a5fa";

type Hsl = { h: number; s: number; l: number };
export type Rgb = [r: number, g: number, b: number];

function hexToRgb(input: string | undefined): Rgb | null {
  const m = /^#?([0-9a-f]{3}|[0-9a-f]{6})$/i.exec((input ?? "").trim());
  if (!m) return null;
  const hex =
    m[1].length === 3
      ? m[1]
          .split("")
          .map((c) => c + c)
          .join("")
      : m[1];
  return [
    parseInt(hex.slice(0, 2), 16) / 255,
    parseInt(hex.slice(2, 4), 16) / 255,
    parseInt(hex.slice(4, 6), 16) / 255,
  ];
}

function rgbToHsl([r, g, b]: Rgb): Hsl {
  const max = Math.max(r, g, b);
  const min = Math.min(r, g, b);
  const l = (max + min) / 2;
  const d = max - min;
  if (d === 0) return { h: 0, s: 0, l };
  const s = d / (1 - Math.abs(2 * l - 1));
  let h: number;
  if (max === r) h = ((g - b) / d) % 6;
  else if (max === g) h = (b - r) / d + 2;
  else h = (r - g) / d + 4;
  return { h: (h * 60 + 360) % 360, s, l };
}

function hslToRgb({ h, s, l }: Hsl): Rgb {
  const c = (1 - Math.abs(2 * l - 1)) * s;
  const x = c * (1 - Math.abs(((h / 60) % 2) - 1));
  const m = l - c / 2;
  const k = Math.floor((((h % 360) + 360) % 360) / 60);
  const [r, g, b] = [
    [c, x, 0],
    [x, c, 0],
    [0, c, x],
    [0, x, c],
    [x, 0, c],
    [c, 0, x],
  ][k];
  return [r + m, g + m, b + m];
}

const clamp = (v: number, lo: number, hi: number) => Math.min(hi, Math.max(lo, v));

/** The profile's colour as the entry uses it: its own, or the app's blue if it is not a hex colour. */
export function entryColor(color: string | undefined): string {
  return hexToRgb(color) ? (color as string).trim() : FALLBACK_COLOR;
}

/** A colour as light: its hue kept, bright enough to glow and full enough not to grey out. */
function lit(c: Hsl, lift = 0): Rgb {
  return hslToRgb({
    h: c.h,
    s: clamp(c.s * 1.2 + 0.2, 0.7, 1),
    l: clamp(c.l + lift, 0.46, 0.6),
  });
}

/** How many colours the light is made of. */
export const PALETTE_SIZE = 6;

/**
 * The colours of the light, strongest first: the avatar picture's own distinct colours
 * (hex, strongest first) with the profile's colour among them, or, when the picture gives
 * none, the profile's colour and its near neighbours on the wheel. Never one flat colour,
 * and never the whole rainbow: a small family that belongs to this profile.
 */
export function entryPalette(color: string | undefined, picture?: readonly string[] | null): Rgb[] {
  const base = rgbToHsl(hexToRgb(color) ?? (hexToRgb(FALLBACK_COLOR) as Rgb));
  const found = (picture ?? [])
    .map((c) => hexToRgb(c))
    .filter((c): c is Rgb => c != null)
    .map(rgbToHsl)
    .filter((c) => c.s > 0.12);
  const out: Rgb[] = [];
  if (found.length >= 2) {
    out.push(lit(found[0]), lit(found[1]), lit(base));
    for (const c of found.slice(2)) out.push(lit(c));
  } else {
    const first = found[0] ?? base;
    out.push(lit(first), lit(base, 0.06));
    for (const turn of [28, -28, 52]) out.push(lit({ ...base, h: base.h + turn }));
  }
  // Round the count out with paler turns of what is there, so every slot holds a colour.
  for (let i = 0; out.length < PALETTE_SIZE; i += 1) {
    const [r, g, b] = out[i % out.length];
    out.push([r + (1 - r) * 0.45, g + (1 - g) * 0.45, b + (1 - b) * 0.45]);
  }
  return out.slice(0, PALETTE_SIZE);
}

// ---------------------------------------------------------------------------------------
// The camera

const easeInOut = (p: number) => (p < 0.5 ? 4 * p * p * p : 1 - (-2 * p + 2) ** 3 / 2);
const easeOut = (p: number) => 1 - (1 - p) ** 3;
const smooth = (a: number, b: number, v: number) => {
  const p = clamp((v - a) / (b - a), 0, 1);
  return p * p * (3 - 2 * p);
};

/** How much the avatar swells while it gathers, before the push. */
const GATHER_SWELL = 1.36;
/** How the push gathers pace: 1 would be a steady approach, more starts gentler and ends faster. */
const RUSH_POWER = 1.6;
/** The avatar's copy keeps growing this long past the hit, though by then it is not seen. */
const DISC_TAIL = 150;

/** How far the camera has pushed in when the avatar would fill the window (a logarithm). */
export function rushDepth(size: number, cover: number): number {
  return Math.log(cover / (size * GATHER_SWELL));
}

/**
 * How far the camera has pushed in at `ms`, as a logarithm of how much things have grown.
 * Nothing until the push begins; through the push it gathers pace; after the hit it
 * carries on at the pace it had reached, a little faster still, and never stops.
 */
export function cameraAt(t: EntryTimeline, depth: number, ms: number): number {
  const start = t.appear + t.gather;
  if (ms <= start) return 0;
  if (ms <= t.fillAt) return depth * ((ms - start) / t.rush) ** RUSH_POWER;
  const rate = (depth * RUSH_POWER) / t.rush;
  const past = ms - t.fillAt;
  return depth + rate * past * (1 + (0.35 * past) / t.flight);
}

export type LightState = {
  /** The camera's push, as `cameraAt`. */
  zoom: number;
  /** Its pace now, per second: how hard the strands streak. */
  speed: number;
  /** How black the window is, 0 to 1. */
  cover: number;
  /** How far the strands have shot out of the avatar, 0 to 1. */
  ignite: number;
  /** The ball of light the avatar turns into, 0 to 1. */
  glow: number;
  /** The flash at the hit, 0 to 1. */
  flash: number;
  /** All the light together, fading out at the very end, 1 to 0. */
  light: number;
  // The picture turning into the strands, where there is a picture to turn:
  /** Its bright parts flaring as the push begins, 0 to 1 and back. */
  flare: number;
  /** Its upright columns drawn out above and below the avatar, 0 to 1. */
  stretch: number;
  /** Those columns narrowing to strands with black between them, 0 to 1. */
  comb: number;
  /** The strands leaving the picture's colours for the palette's, 0 to 1. */
  tint: number;
  /** Whether the picture is drawn in the light at all: from the push until it is all strands. */
  shown: number;
};

/** Everything the light needs to know about one moment. */
export function lightAt(t: EntryTimeline, depth: number, ms: number): LightState {
  const start = t.appear + t.gather;
  const zoom = cameraAt(t, depth, ms);
  const lifted = t.fillAt + t.flight * 0.5;
  return {
    zoom,
    speed: (cameraAt(t, depth, ms + 8) - cameraAt(t, depth, ms - 8)) / 0.016,
    cover: Math.min(smooth(0, t.coverIn, ms), 1 - smooth(t.fillAt + 40, lifted, ms)),
    ignite: smooth(Math.max(0, start - 220), start + t.rush * 0.4, ms),
    glow: smooth(start, start + t.rush * 0.5, ms) * (1 - smooth(t.fillAt - 60, t.fillAt + 220, ms)),
    flash:
      ms < t.fillAt
        ? smooth(t.fillAt - 90, t.fillAt, ms)
        : Math.exp(-(ms - t.fillAt) / (t.flight * 0.11)),
    light: 1 - smooth(t.fillAt + t.flight * 0.6, t.endAt, ms),
    // Brisk: the lines are there well inside the first half of the push.
    flare:
      smooth(start - 80, start + t.rush * 0.12, ms) *
      (1 - smooth(start + t.rush * 0.2, start + t.rush * 0.42, ms)),
    stretch: smooth(start + t.rush * 0.02, start + t.rush * 0.3, ms) ** 2,
    comb: smooth(start + t.rush * 0.2, start + t.rush * 0.5, ms),
    tint: smooth(start + t.rush * 0.42, start + t.rush * 0.95, ms),
    shown: ms < start ? 0 : 1 - smooth(start + t.rush * 0.5, start + t.rush * 0.68, ms),
  };
}

export type DiscFrame = {
  offset: number;
  /** Offset of its centre from the middle of the window, in pixels. */
  x: number;
  y: number;
  /** Its diameter, in pixels. */
  size: number;
  /** The copy gives way to the light: at once where the light draws the picture itself. */
  opacity: number;
};

/**
 * The avatar's own path: to the middle of the window, then growing as the camera pushes
 * into it, by the same law as the light (`cameraAt`), so the two are one move. Where the
 * light draws the picture too (`merged`), this copy only hands over to it, in the same
 * place at the same size, in the first moments of the push; otherwise it fades into the
 * ball of light it becomes, well before it would be seen blown up.
 * Offsets are fractions of `discDuration`.
 */
export function discFrames(
  t: EntryTimeline,
  from: { x: number; y: number; size: number },
  cover: number,
  /** The light draws the picture itself and turns it into the strands (`LightState.shown`). */
  merged = false,
): DiscFrame[] {
  const total = discDuration(t);
  const frames: DiscFrame[] = [];
  const held = from.size * GATHER_SWELL;
  const depth = rushDepth(from.size, cover);
  if (t.appear > 0) {
    const steps = 6;
    for (let i = 0; i <= steps; i += 1) {
      const p = i / steps;
      frames.push({
        offset: (p * t.appear) / total,
        x: 0,
        y: 0,
        size: held * (0.62 + 0.38 * easeOut(p)),
        opacity: Math.min(1, p * 1.6),
      });
    }
  }
  if (t.gather > 0) {
    const steps = 10;
    for (let i = t.appear > 0 ? 1 : 0; i <= steps; i += 1) {
      const p = i / steps;
      const e = easeInOut(p);
      frames.push({
        offset: (t.appear + p * t.gather) / total,
        x: from.x * (1 - e),
        y: from.y * (1 - e),
        size: from.size * (1 + (GATHER_SWELL - 1) * e),
        opacity: 1,
      });
    }
  }
  const start = t.appear + t.gather;
  const steps = 22;
  for (let i = 1; i <= steps; i += 1) {
    const ms = start + (i / steps) * (t.rush + DISC_TAIL);
    frames.push({
      offset: ms / total,
      x: 0,
      y: 0,
      size: held * Math.exp(cameraAt(t, depth, ms)),
      opacity: merged
        ? 1 - smooth(start, start + t.rush * 0.1, ms)
        : 1 - smooth(start + t.rush * 0.22, start + t.rush * 0.6, ms),
    });
  }
  return frames;
}

export function discDuration(t: EntryTimeline): number {
  return t.fillAt + DISC_TAIL;
}

// ---------------------------------------------------------------------------------------
// The stage registers itself here

let stage: ((req: EntryRequest) => void) | null = null;

/** The mounted stage registers here; with none mounted an entry is just the switch. */
export function registerProfileEntry(next: ((req: EntryRequest) => void) | null): void {
  stage = next;
}

function prefersReducedMotion(): boolean {
  return (
    typeof window !== "undefined" &&
    !!window.matchMedia?.("(prefers-reduced-motion: reduce)").matches
  );
}

/**
 * Plays the entry and makes the switch under it. Returns false when there is nothing to
 * play it (no stage, or the person asked for less motion): the caller then makes the
 * switch itself.
 */
export function playProfileEntry(req: EntryRequest): boolean {
  if (!stage || prefersReducedMotion()) return false;
  if (typeof Element === "undefined" || typeof Element.prototype.animate !== "function") {
    return false;
  }
  stage(req);
  return true;
}
