import { LOAF_KEYS } from "./keys";

// docs/identity/v2/scenes.js, where the movements are drawn; the Mac's LoafScene.swift is the same.

/** What of the cat moves, at rest; docs/identity/v2/rig.js says what each one is. */
export const LOAF_REST = {
  y: 0,
  sq: 0,
  g0: 0,
  g1: 0,
  g2: 0,
  l0: 0,
  l1: 0,
  l2: 0,
  l3: 0,
  r0: 0,
  r1: 0,
  r2: 0,
  r3: 0,
  s0: 1,
  s1: 1,
  s2: 1,
  hx: 0,
  hy: 0,
  hr: 0,
  yaw: 0,
  pitch: 0,
  earL: 0,
  earR: 0,
  lid: 0.42,
  yawn: 0,
  plx: 0,
  ply: 0,
  pl: 0,
  prx: 0,
  pry: 0,
  pr: 0,
  ta: 0.25,
  tc: 0.35,
  tw: 0,
  crumbs: 0,
};
export type LoafPose = typeof LOAF_REST;
type Channel = keyof LoafPose;
const CHANNELS = Object.keys(LOAF_REST) as Channel[];

/** [time, value, ease] */
export type LoafKey = readonly [number, number, string?];
export type LoafScript = {
  length: number;
  wave: number;
  breaths: number;
  once: boolean;
  phase: number;
  keys: Partial<Record<Channel, readonly LoafKey[]>>;
};
export type LoafSceneName = "loafing" | "ride";

const EASE: Record<string, (t: number) => number> = {
  io: (t) => (t < 0.5 ? 4 * t ** 3 : 1 - (-2 * t + 2) ** 3 / 2),
  o: (t) => 1 - (1 - t) ** 3.4,
  i: (t) => t ** 2.6,
  l: (t) => t,
  h: (t) => (t < 1 ? 0 : 1),
};

function at(keys: readonly LoafKey[], t: number): number {
  if (t <= keys[0][0]) return keys[0][1];
  for (let i = 1; i < keys.length; i++) {
    const [t1, v1, ease = "io"] = keys[i];
    if (t > t1) continue;
    const [t0, v0] = keys[i - 1];
    return v0 + (v1 - v0) * EASE[ease]((t - t0) / (t1 - t0 || 1));
  }
  return keys[keys.length - 1][1];
}

/** Ears, tail and slices lag behind, which comes from the movement itself. [stiffness, damping] */
const SPRINGS: [Channel, number, number][] = [
  ["earL", 420, 17],
  ["earR", 360, 16],
  ["ta", 70, 9],
  ["tc", 60, 9],
  ["hr", 520, 34],
  ["r0", 330, 15],
  ["r1", 300, 14],
  ["r2", 330, 15],
  ["r3", 330, 15],
];
const FPS = 120;
const clamp = (v: number, a: number, b: number) => Math.min(b, Math.max(a, v));

function bake(script: LoafScript): LoafPose[] {
  const count = Math.round(script.length * FPS);
  const dt = 1 / FPS;
  const plain = Array.from({ length: count }, (_, f) => {
    const pose = { ...LOAF_REST };
    for (const key of CHANNELS) {
      const keys = script.keys[key];
      if (keys) pose[key] = at(keys, f * dt);
    }
    return pose;
  });
  const springs = SPRINGS.map(([key, k, d]) => ({ key, k, d, x: plain[0][key], v: 0 }));
  const poses: LoafPose[] = [];
  // The first pass only settles the springs, so the last pose of a loop meets its first.
  for (let pass = 0; pass < (script.once ? 1 : 2); pass++)
    for (let f = 0; f < count; f++) {
      const pose = { ...plain[f] };
      const speed = (key: Channel) => (f === 0 ? 0 : (plain[f][key] - plain[f - 1][key]) / dt);
      const up = speed("y") * 0.1 - speed("hy") * 0.16 - speed("sq") * 9;
      const across = speed("hx") * 0.09 + speed("yaw") * 0.012;
      const drive: Partial<LoafPose> = {
        earL: clamp(-up - across, -30, 14),
        earR: clamp(-up + across, -30, 14),
        ta: clamp(-speed("y") * 0.004 + speed("sq") * 0.25, -0.6, 0.6),
        r0: clamp(speed("g0") * 0.035, -9, 9),
        r1: clamp(speed("g1") * 0.03, -7, 7),
        r2: clamp(speed("g2") * 0.025, -6, 6),
      };
      for (const s of springs) {
        s.v += (s.k * (pose[s.key] + (drive[s.key] ?? 0) - s.x) - s.d * s.v) * dt;
        s.x += s.v * dt;
        pose[s.key] = s.x;
      }
      const turn = ((f * dt) / script.length) * Math.PI * 2;
      pose.sq += Math.sin(turn * script.breaths) * 0.011;
      pose.tw = turn * script.wave + script.phase;
      poses[f] = pose;
    }
  return poses;
}

const baked = new Map<LoafSceneName, LoafPose[]>();
function posesOf(name: LoafSceneName): LoafPose[] {
  const here = baked.get(name);
  if (here) return here;
  const made = bake(LOAF_KEYS[name]);
  baked.set(name, made);
  return made;
}

/** A scene that is played once stays at its last pose. */
export function loafPose(name: LoafSceneName, seconds: number): LoafPose {
  const { length, once } = LOAF_KEYS[name];
  const poses = posesOf(name);
  const t = once ? Math.max(0, seconds) : ((seconds % length) + length) % length;
  return poses[Math.min(poses.length - 1, Math.floor(t * FPS))];
}

/** The ride taken up from wherever the cat is: a film is ready when it is ready. */
export function rideFrom(from: LoafPose): (seconds: number) => LoafPose {
  // The tail's wave goes on from where it is; only its beat is the new scene's.
  const ahead = from.tw - loafPose("ride", 0).tw;
  return (seconds) => {
    const to = loafPose("ride", seconds);
    const share = 1 - (1 - clamp(seconds / 0.3, 0, 1)) ** 3;
    const pose = { ...to };
    for (const key of CHANNELS) pose[key] = from[key] + (to[key] - from[key]) * share;
    pose.tw = to.tw + ahead;
    return pose;
  };
}
