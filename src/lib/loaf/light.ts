// The cat takes the light of the film (docs/identity/v2/lit.js). Everything is OKLab, so equal numbers look equally
// bright.

type Lab = [number, number, number];
const PARTS = ["body", "bake", "crust", "crumb", "hole", "ink", "tongue"] as const;
export type LoafCoat = Record<(typeof PARTS)[number], Lab>;

const RAD = Math.PI / 180;
const step = (a: number, b: number, v: number) => {
  const t = Math.min(1, Math.max(0, (v - a) / (b - a)));
  return t * t * (3 - 2 * t);
};
const lab = (l: number, c: number, h: number): Lab => [
  l,
  c * Math.cos(h * RAD),
  c * Math.sin(h * RAD),
];
const blend = (a: Lab, b: Lab, t: number): Lab => [
  a[0] + (b[0] - a[0]) * t,
  a[1] + (b[1] - a[1]) * t,
  a[2] + (b[2] - a[2]) * t,
];
const apart = (a: number, b: number) => Math.abs(((a - b + 540) % 360) - 180);
const linear = (v: number) => (v <= 0.04045 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4);

function fromRgb(r: number, g: number, b: number): Lab {
  const [R, G, B] = [r, g, b].map((v) => linear(v / 255));
  const l = Math.cbrt(0.4122214708 * R + 0.5363325363 * G + 0.0514459929 * B);
  const m = Math.cbrt(0.2119034982 * R + 0.6806995451 * G + 0.1073969566 * B);
  const s = Math.cbrt(0.0883024619 * R + 0.2817188376 * G + 0.6299787005 * B);
  return [
    0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s,
    1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s,
    0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s,
  ];
}

/** A hue, and how much colour the film has: 1 is a full coat, 0 is silver. */
export type FilmLight = { h: number; k: number };

/** The size of the small copy of a picture that `filmLight` reads. */
export const LIGHT_SAMPLE = { width: 24, height: 20 };
const BINS = 36;

/**
 * The colour people would name: the vivid one rather than the one that covers most of it, hence the power on chroma.
 * Skin and old paper are in nearly every poster, so they only win when little else is there.
 */
export function filmLight(rgba: ArrayLike<number>): FilmLight {
  const bins = new Float64Array(BINS);
  const seen: [number, number][] = [];
  let strength = 0;
  for (let i = 0; i < rgba.length; i += 4) {
    const [l, a, b] = fromRgb(rgba[i], rgba[i + 1], rgba[i + 2]);
    const c = Math.hypot(a, b);
    const h = (Math.atan2(b, a) / RAD + 360) % 360;
    strength += c;
    const skin = apart(h, 52) < 18 && c < 0.13 ? 0.45 : 1;
    const w = c ** 1.5 * step(0.12, 0.3, l) * (1 - step(0.9, 1, l)) * skin;
    bins[Math.floor((h / 360) * BINS) % BINS] += w;
    seen.push([h, w]);
  }
  const sum = (i: number) =>
    [-2, -1, 0, 1, 2].reduce((s, d) => s + bins[(i + d + BINS) % BINS] * (1 - Math.abs(d) / 3), 0);
  let best = 0;
  for (let i = 1; i < BINS; i++) if (sum(i) > sum(best)) best = i;
  const peak = ((best + 0.5) / BINS) * 360;
  let x = 0;
  let y = 0;
  for (const [h, w] of seen)
    if (apart(h, peak) < 30) {
      x += w * Math.cos(h * RAD);
      y += w * Math.sin(h * RAD);
    }
  const mean = strength / (rgba.length / 4);
  return { h: (Math.atan2(y, x) / RAD + 360) % 360, k: step(0.008, 0.03, mean) };
}

/**
 * Not every hue makes a good coat at the same brightness: red has to be deep or it turns to skin, yellow has to be
 * bright or it turns to mud. [hue, lightness, chroma] of the body.
 */
const COATS = [
  [25, 0.505, 0.128],
  [55, 0.61, 0.082],
  [85, 0.695, 0.092],
  [115, 0.68, 0.1],
  [150, 0.6, 0.066],
  [200, 0.6, 0.06],
  [260, 0.585, 0.076],
  [305, 0.57, 0.078],
  [350, 0.535, 0.105],
];

function bodyAt(h: number): [number, number] {
  for (let i = 0; i < COATS.length; i++) {
    const [h0, l0, c0] = COATS[i];
    const [h1, l1, c1] = COATS[(i + 1) % COATS.length];
    const span = (h1 - h0 + 360) % 360;
    const into = (h - h0 + 360) % 360;
    if (into >= span) continue;
    const t = into / span;
    return [l0 + (l1 - l0) * t, c0 + (c1 - c0) * t];
  }
  return [COATS[0][1], COATS[0][2]];
}

export function loafCoat({ h, k }: FilmLight): LoafCoat {
  const [l, c] = bodyAt(h);
  const of = (dl: number, dc: number, silver: number) =>
    blend([silver, 0, -0.004], lab(l + dl, c * dc, h), k);
  const pale = (light: number, chroma: number) =>
    blend([light, 0, -0.002], lab(light, chroma, h), k);
  const body = of(0, 1, 0.66);
  return {
    body,
    bake: of(-0.15, 1.02, 0.49),
    crust: of(-0.29, 0.72, 0.32),
    crumb: pale(0.94, 0.028),
    hole: pale(0.81, 0.04),
    ink: pale(0.16, 0.024),
    tongue: blend(lab(0.64, 0.1, 25), body, 0.3),
  };
}
export const SILVER_COAT = loafCoat({ h: 285, k: 0 });

/** The mix runs straight across, so no colour turns up that is in neither. */
export function mixedCoat(a: LoafCoat, b: LoafCoat, t: number): LoafCoat {
  if (t <= 0) return a;
  if (t >= 1) return b;
  const mixed = { ...a };
  for (const part of PARTS) mixed[part] = blend(a[part], b[part], t);
  return mixed;
}

const css = ([l, a, b]: Lab) => `oklab(${l.toFixed(4)} ${a.toFixed(4)} ${b.toFixed(4)})`;
export type LoafPaint = Record<keyof LoafCoat, string>;
export function paintOf(coat: LoafCoat): LoafPaint {
  return Object.fromEntries(PARTS.map((part) => [part, css(coat[part])])) as LoafPaint;
}
