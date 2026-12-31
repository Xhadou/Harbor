import type { LoafPaint } from "./light";
import type { LoafPose } from "./scene";

// docs/identity/v2/rig.js: from numbers to SVG, the cat lying with its head to the right. tests/loaf-cat.test.ts holds
// it to that drawing.

/** What of the drawing is shown. The bar it lies on is at the lower edge. */
export const LOAF_VIEW = "-10 18 500 220";

const G = 236; // the floor
const D = 17; // how much of a slice's cut face is seen
const CUTS = [158, 201, 244]; // where the loaf is scored, and where it comes apart
const END = 300;
const EDGES = [0, ...CUTS, END];
const crest = (x: number) => 98 - 0.0028 * (x - 196) ** 2;
const n = (v: number) => Math.round(v * 100) / 100;
const clamp = (v: number, a = 0, b = 1) => Math.min(b, Math.max(a, v));
const mix = (a: number, b: number, t: number) => a + (b - a) * t;

type Three = readonly [number, number, number];
const gaps = (p: LoafPose): Three => [p.g0, p.g1, p.g2];
const lifts = (p: LoafPose) => [p.l0, p.l1, p.l2, p.l3];
const tilts = (p: LoafPose) => [p.r0, p.r1, p.r2, p.r3];

/** A baker's score: a leaf-shaped opening from (x1, y1) to (x2, y2), w wide at its middle. */
function score(x1: number, y1: number, x2: number, y2: number, w: number): string {
  const mx = (x1 + x2) / 2;
  const my = (y1 + y2) / 2;
  const l = Math.hypot(x2 - x1, y2 - y1);
  const nx = (-(y2 - y1) / l) * w;
  const ny = ((x2 - x1) / l) * w;
  return `M${x1} ${y1}Q${mx + nx} ${my + ny} ${x2} ${y2}Q${mx - nx} ${my - ny} ${x1} ${y1}Z`;
}

const near = (b: number, h: number) =>
  `C${n(b - D)} ${n(G - h * 0.66)} ${n(b - D * 0.8)} ${n(G - h)} ${n(b)} ${n(G - h)}`;
const nearDown = (b: number, h: number) =>
  `C${n(b - D * 0.8)} ${n(G - h)} ${n(b - D)} ${n(G - h * 0.66)} ${n(b - D)} ${G}`;
// The crest is a parabola, which one quadratic curve follows exactly.
const along = (from: number, to: number) => {
  const m = (from + to) / 2;
  const c = 2 * crest(m) - (crest(from) + crest(to)) / 2;
  return `Q${n(m)} ${n(G - c)} ${n(to)} ${n(G - crest(to))}`;
};
const CAP = `M${CUTS[0] - D} ${G}H124Q100 ${G} 100 ${G - 24}C100 ${G - 68} ${CUTS[0] - 34} ${n(G - crest(CUTS[0]) + 7.2)} ${CUTS[0]} ${n(G - crest(CUTS[0]))}`;
const face = (b: number) => {
  const h = crest(b);
  return `M${b - D + 3} ${G}Q${b - D} ${G} ${b - D} ${G - 5}${near(b, h)}C${n(b + D * 0.8)} ${n(G - h)} ${b + D} ${n(G - h * 0.66)} ${b + D} ${G - 8}Q${b + D} ${G - 3} ${b + D - 4} ${G - 3}Z`;
};
const HOLES: Three[] = [
  [-3, -18, 2.6],
  [4, 2, 2],
  [-4, 20, 2.2],
];

/** Shell and crust of each slice never change. */
const SLICES = [0, 1, 2, 3].map((i) => {
  const right = EDGES[i + 1];
  const h = crest(right);
  if (i === 0)
    return {
      shell: `${CAP}${nearDown(right, h)}Z`,
      bake: `M104 ${G - 52}C112 ${G - 78} ${right - 30} ${n(G - h + 6)} ${right} ${n(G - h)}C${right - 8} ${n(G - h)} ${right - 12} ${n(G - h * 0.92)} ${right - 14} ${n(G - h * 0.8)}C132 ${n(G - h * 0.76)} 116 ${G - 60} 104 ${G - 52}Z`,
    };
  const left = EDGES[i];
  const hl = crest(left);
  return {
    shell: `M${left - D} ${G}${near(left, hl)}${along(left, right)}${nearDown(right, h)}Z`,
    bake: `M${left - 14} ${n(G - hl * 0.8)}C${left - 12} ${n(G - hl * 0.92)} ${left - 8} ${n(G - hl)} ${left} ${n(G - hl)}${along(left, right)}C${right - 8} ${n(G - h)} ${right - 12} ${n(G - h * 0.92)} ${right - 14} ${n(G - h * 0.8)}Q${(left + right) / 2 - 14} ${n(G - crest((left + right) / 2) * 0.8)} ${left - 14} ${n(G - hl * 0.8)}Z`,
  };
});

function slice(i: number, p: LoafPose, c: LoafPaint): string {
  const right = EDGES[i + 1];
  const h = crest(right);
  const tilt = tilts(p);
  let out = "";
  if (i < 3 && (gaps(p)[i] > 0.3 || Math.abs(tilt[i] - tilt[i + 1]) > 0.4)) {
    const cut = face(right);
    out += `<path d="${cut}" fill="${c.crust}"/><path d="${cut}" transform="translate(${right} ${n(G - h * 0.47)}) scale(0.8 ${0.8 + 0.06}) translate(${-right} ${n(-(G - h * 0.5))})" fill="${c.crumb}"/>`;
    for (const [x, y, r] of HOLES)
      out += `<ellipse cx="${right + x}" cy="${n(G - h * 0.5 + y)}" rx="${r * 0.7}" ry="${r}" fill="${c.hole}"/>`;
  }
  // One hairline of the same colour closes the seam between two slices at rest.
  const { shell, bake } = SLICES[i];
  return `${out}<path d="${shell}" fill="${c.body}" stroke="${c.body}" stroke-width=".7"/><path d="${bake}" fill="${c.bake}" stroke="${c.bake}" stroke-width=".7"/>`;
}

/** The score belongs to the crust of the slice on its left and widens into the gap. */
function scoreOn(i: number, p: LoafPose, c: LoafPaint): string {
  const s = [p.s0, p.s1, p.s2][i];
  const open = clamp(1 - gaps(p)[i] / 7);
  if (s < 0.02 || open < 0.02) return "";
  const b = CUTS[i];
  const h = crest(b);
  const [x1, y1, x2, y2] = [b - 1, G - h * 0.95, b - 19, G - h * 0.44];
  return `<path d="${score(x1, y1, mix(x1, x2, s), mix(y1, y2, s), 7.5 * open * Math.sqrt(s))}" fill="${c.crumb}"/>`;
}

function tail(p: LoafPose, c: LoafPaint, x: number, y: number): string {
  let a = 178 - p.ta * 48;
  const points: [number, number][] = [[x, y]];
  for (let i = 0; i < 9; i++) {
    const last = points[points.length - 1];
    const r = (a * Math.PI) / 180;
    points.push([last[0] + Math.cos(r) * 10.5, last[1] - Math.sin(r) * 10.5]);
    a -= 3 + p.tc * 22 + Math.sin(p.tw - i * 0.6) * 7;
  }
  const path = (list: [number, number][]) => {
    let d = `M${n(list[0][0])} ${n(list[0][1])}`;
    for (let i = 1; i < list.length - 1; i++) {
      const mx = (list[i][0] + list[i + 1][0]) / 2;
      const my = (list[i][1] + list[i + 1][1]) / 2;
      d += `Q${n(list[i][0])} ${n(list[i][1])} ${n(mx)} ${n(my)}`;
    }
    const e = list[list.length - 1];
    return `${d}L${n(e[0])} ${n(e[1])}`;
  };
  const s = `fill="none" stroke-width="17" stroke-linecap="round" stroke-linejoin="round"`;
  return `<path d="${path(points)}" ${s} stroke="${c.body}"/><path d="${path(points.slice(-4))}" ${s} stroke="${c.bake}"/>`;
}

const HEAD =
  "M19 85Q5 85 5 70C5 55 8.500 45 16 36.500C24 27 36 21.500 50 21.500S76 27 84 36.500C91.500 45 95 55 95 70Q95 85 81 85Z";
const CROWN =
  "M10.500 45.500C12 42 14 39 16 36.500C24 27 36 21.500 50 21.500S76 27 84 36.500C86 39 88 42 89.500 45.500C80 39 66 36.500 50 36.500S20 39 10.500 45.500Z";
const EAR = "M17 43L17.600 16.500Q18.800 9.500 25 13.300L43 25.500Q34 46 17 43Z";
const EAR_IN = "M20.500 33L22.300 20.500Q22.800 18 25 19.300L33.500 25.300Q26 28 20.500 33Z";
const NOSE = "M46 63.5Q50 61.7 54 63.5Q54.4 66.9 50 69.1Q45.6 66.9 46 63.5Z";

function eye(p: LoafPose, c: LoafPaint): string {
  const lid = clamp(p.lid);
  if (lid > 0.86)
    return `<path d="M-7 1C-4.200 7.200 4.200 7.200 7 1" fill="none" stroke="${c.ink}" stroke-width="4.600" stroke-linecap="round"/>`;
  const ry = 8.8;
  const rx = 7;
  const cut = -ry + 2 * ry * lid;
  const half = rx * Math.sqrt(Math.max(0, 1 - (cut / ry) ** 2));
  const shine = `<circle cx="2.300" cy="${n(Math.max(-3.4, cut + 3.4))}" r="2" fill="${c.crumb}"/>`;
  return lid < 0.08
    ? `<ellipse rx="${rx}" ry="${ry}" fill="${c.ink}"/>${shine}`
    : `<path d="M${n(-half + 1)} ${n(cut + 1)}A${rx - 1} ${ry - 1} 0 ${lid > 0.5 ? 0 : 1} 0 ${n(half - 1)} ${n(cut + 1)}Q0 ${n(cut - 0.6)} ${n(-half + 1)} ${n(cut + 1)}Z" fill="${c.ink}" stroke="${c.ink}" stroke-width="2.800" stroke-linejoin="round"/>${lid < 0.66 ? shine : ""}`;
}

/** Drawn on the logo's own grid. `yaw` is an angle: at 0 it faces you. */
function head(p: LoafPose, c: LoafPaint, id: string): string {
  const yaw = (p.yaw * Math.PI) / 180;
  const on = (deg: number) => {
    const a = yaw + (deg * Math.PI) / 180;
    return { x: 50 + 47 * Math.sin(a), k: Math.cos(a) };
  };
  const py = p.pitch * 7;
  const eyes = [-28, 28]
    .map((deg) => {
      const { x, k } = on(deg);
      if (k < 0.12) return "";
      return `<g transform="translate(${n(x)} ${n(59 + py)}) scale(${n(clamp(k * 1.12))} 1)">${eye(p, c)}</g>`;
    })
    .join("");
  const mid = on(0);
  let muzzle = "";
  if (mid.k > 0.05) {
    const open = p.yawn;
    const mouth =
      open > 0.04
        ? `<ellipse cx="50" cy="${n(70 + open * 4)}" rx="${n(5 + open * 5)}" ry="${n(open * 11)}" fill="${c.ink}"/><ellipse cx="50" cy="${n(72 + open * 8)}" rx="${n(open * 6)}" ry="${n(open * 5)}" fill="${c.tongue}"/>`
        : "";
    muzzle = `<g transform="translate(${n(mid.x)} ${n(py * 1.25 - open * 4)}) translate(0 65) scale(${n(clamp(mid.k * 1.1))} 1) translate(-50 -65)">${mouth}<path d="${NOSE}" fill="${c.ink}"/></g>`;
  }
  const marks = [-15, 0, 15]
    .map((deg) => {
      const { x, k } = on(deg * 1.05);
      if (k < 0.1) return "";
      return `<path d="${score(x + 3 * k, 25.5 + Math.abs(deg) * 0.06, x - 3 * k, 43 + py * 0.5, 5 * clamp(k * 1.1))}" fill="${c.crumb}"/>`;
    })
    .join("");
  const shift = -Math.sin(yaw) * 3;
  const ear = (right: boolean, a: number) =>
    `<g transform="${right ? "translate(100 0) scale(-1 1)" : ""} translate(${n(right ? -shift : shift)} 0) translate(28 33) rotate(${n(a)}) translate(-28 -33)"><path d="${EAR}" fill="${c.bake}"/><path d="${EAR_IN}" fill="${c.crust}"/></g>`;
  return `<clipPath id="${id}"><path d="${HEAD}"/></clipPath>${ear(false, p.earL)}${ear(true, p.earR)}<path d="${HEAD}" fill="${c.body}"/><path d="${CROWN}" fill="${c.bake}"/><g clip-path="url(#${id})">${marks}${muzzle}${eyes}</g>`;
}

function paw(x: number, y: number, c: LoafPaint, fromX: number, fromY: number): string {
  return `<path d="M${n(fromX)} ${n(fromY)}Q${n(mix(fromX, x, 0.45))} ${n(Math.min(fromY, y) - 1)} ${n(x)} ${n(y)}" fill="none" stroke="${c.bake}" stroke-width="19" stroke-linecap="round"/><g transform="translate(${n(x)} ${n(y)})"><rect x="-15" y="-10" width="30" height="20" rx="10" fill="${c.crumb}"/><path d="M-3.500 9.500V4.500M4.500 9.500V4.500" stroke="${c.crust}" stroke-width="2.200" stroke-linecap="round"/></g>`;
}

const CRUMBS = [
  [150, -90, 150, 3],
  [176, 60, 190, 2.4],
  [214, -50, 210, 2.6],
  [226, 90, 160, 2],
  [262, 40, 200, 3],
  [128, -130, 110, 2.2],
];
function crumbs(t: number, c: LoafPaint): string {
  if (t <= 0 || t >= 1) return "";
  return CRUMBS.map(([x, vx, vy, r], i) => {
    const T = t * 0.95;
    const y = Math.min(G - r, G - 20 - vy * T + 420 * T * T);
    return `<rect x="${n(x + vx * T - r)}" y="${n(y - r)}" width="${r * 2}" height="${r * 2}" rx="${r * 0.6}" transform="rotate(${n(t * 300 + i * 40)} ${n(x + vx * T)} ${n(y)})" fill="${i % 2 ? c.crumb : c.bake}" opacity="${n(clamp((1 - t) * 5))}"/>`;
  }).join("");
}

/** `id` names the clip of its head, which has to be its own on the page. */
export function loafFigure(p: LoafPose, c: LoafPaint, id: string): string {
  const [g0, g1, g2] = gaps(p);
  const total = g0 + g1 + g2;
  const off = [0, g0, g0 + g1, total].map((v) => v - total / 2);
  const lift = lifts(p);
  const tilt = tilts(p);
  const hx = 316 + off[3] + p.hx;
  const raised = Math.abs(p.hr) * 0.95;
  const chin = `<g transform="translate(${n(hx - 5)} ${n(G + p.hy - raised)}) rotate(${n(p.hr)}) scale(1.42) translate(-50 -85)"><path d="${HEAD}" fill="${c.crust}" opacity=".5"/></g>`;
  const slices = [0, 1, 2, 3]
    .map((i) => {
      const pivot = i === 0 ? 135 : (EDGES[i] + EDGES[i + 1]) / 2 - 8;
      return `<g transform="translate(${n(off[i])} ${n(-lift[i])}) rotate(${n(tilt[i])} ${pivot} ${G})">${slice(i, p, c)}${i < 3 ? scoreOn(i, p, c) : ""}</g>`;
    })
    .join("");
  // A score lies across the seam, so it is drawn again over the slice to its right while shut.
  const seams = [0, 1, 2]
    .filter((i) => gaps(p)[i] < 1.5 && Math.abs(lift[i] - lift[i + 1]) < 2)
    .map((i) => `<g transform="translate(${n(off[i])} ${n(-lift[i])})">${scoreOn(i, p, c)}</g>`)
    .join("");
  const left = p.pl > 0.02 ? paw(hx + 14 + p.plx, G - 9 + p.ply, c, hx - 14, G - 16) : "";
  const right = p.pr > 0.02 ? paw(hx + 24 + p.prx, G - 9 + p.pry, c, hx + 6, G - 14) : "";
  // The chest fills the space under a lifted chin.
  const x = 300 + off[3] + p.hx * 0.5;
  const chest = `<path d="M${n(x - 30)} ${G}V${G - 44}H${n(x + 26)}Q${n(x + 48)} ${G - 40} ${n(x + 50)} ${G - 16}Q${n(x + 50)} ${G} ${n(x + 34)} ${G}Z" fill="${c.body}"/>`;
  const top = `<g transform="translate(${n(hx)} ${n(G + p.hy - raised)}) rotate(${n(p.hr)}) scale(1.42) translate(-50 -85)">${head(p, c, id)}</g>`;
  return `<g transform="translate(6 0)"><g transform="translate(236 ${n(G - p.y)}) scale(${n(1 + p.sq * 0.55)} ${n(1 - p.sq)}) translate(-236 ${-G})">${tail(p, c, 114 + off[0], G - 13 - p.l0)}${slices}${seams}${chest}${chin}${left}${right}${top}</g>${crumbs(p.crumbs, c)}</g>`;
}
