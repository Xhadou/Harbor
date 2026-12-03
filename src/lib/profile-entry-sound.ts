// The sound that goes with entering the app as a profile (lib/profile-entry). One resolved
// hit in D, and silence until the lines appear: then a plucked chord heard backwards,
// swelling as they form; a beat of nothing;
// then a struck knock with a low body under it, and an open chord blooming out of the hit
// into a room. It is the app's own sound and not anyone else's, and it is the same every
// time, which is what makes it the app's.
//
// It is built from maths and not from a recording, so there is no file to ship, and it is
// rendered once, ahead of the press, into a buffer: that is what lets part of it run
// backwards, and it means the press only has to start a buffer playing.
//
// What it is built on, since none of it can be judged by eye:
//  - A laptop's speakers give almost nothing below about 120 Hz. The weight of the hit is
//    therefore a body at 73-110 Hz driven hard enough to carry harmonics at 150-450 Hz,
//    with a knock above it; the true sub is there for headphones and nothing depends on it.
//  - A struck thing rings in several tones at once that are not multiples of each other
//    and die at different rates (high ones first). The knock and the tick are made that
//    way; a single oscillator through a filter never sounds struck.
//  - Plain decaying noise makes a bright, grainy room. This room has a short wait, a few
//    early echoes on either side, and a tail of sparse clicks that dulls as it dies.

import type { EntryTimeline, EntryVariant } from "@/lib/profile-entry";

const RATE = 48000;
/** D3. The body sits an octave under it, the bloom an octave and more above. */
const ROOT = 146.83;
/** The swell stops this long before the hit: the gap is what makes the hit land. */
const DIP = 0.07;

type AudioCtor = typeof AudioContext;
type OfflineCtor = typeof OfflineAudioContext;

/** A fixed sequence of noise, so the sound is the same every time. */
function sequence(seed: number): () => number {
  let s = seed;
  return () => {
    s = (Math.imul(s, 1664525) + 1013904223) | 0;
    return (s >>> 0) / 2147483648 - 1;
  };
}

function offline(seconds: number): OfflineAudioContext | null {
  const Ctor: OfflineCtor | undefined =
    globalThis.OfflineAudioContext ??
    (globalThis as unknown as { webkitOfflineAudioContext?: OfflineCtor })
      .webkitOfflineAudioContext;
  return Ctor ? new Ctor(2, Math.ceil(seconds * RATE), RATE) : null;
}

/** The room: a short wait, early echoes left and right, then a sparse tail that dulls as it dies. */
function roomBuffer(c: BaseAudioContext): AudioBuffer {
  const seconds = 2.0;
  const buffer = c.createBuffer(2, Math.round(RATE * seconds), RATE);
  const wait = Math.round(RATE * 0.018);
  for (let ch = 0; ch < 2; ch += 1) {
    const data = buffer.getChannelData(ch);
    const next = sequence(ch === 0 ? 0x51f15e : 0x7a3c91);
    for (let e = 0; e < 8; e += 1) {
      const at = wait + Math.round(RATE * (0.006 + 0.0047 * e + Math.abs(next()) * 0.003));
      // Alternate sides, so the echoes are heard round the listener and not in the middle.
      data[at] += (e % 2 === ch ? 0.5 : 0.22) * 0.82 ** e * (next() > 0 ? 1 : -1);
    }
    // Sparse single clicks, about 2800 a second: smoother to the ear than solid noise.
    const from = wait + Math.round(RATE * 0.045);
    for (let i = from; i < data.length; i += 1) {
      if (Math.abs(next()) > 2800 / RATE) continue;
      const p = (i - from) / (data.length - from);
      data[i] += (next() > 0 ? 1 : -1) * Math.exp(-6.9 * p * (seconds / 1.6)) * 0.6;
    }
    // The tail loses its top as it goes: a one-pole filter closing from about 8 kHz to 1.5 kHz.
    let held = 0;
    for (let i = from; i < data.length; i += 1) {
      const p = (i - from) / (data.length - from);
      const cutoff = 8000 * (1500 / 8000) ** p;
      const k = 1 - Math.exp((-2 * Math.PI * cutoff) / RATE);
      held += k * (data[i] - held);
      data[i] = held;
    }
  }
  return buffer;
}

/** A plucked string (a ring of noise passed round a delay, each pass a little duller), added into `out`. */
function pluck(out: Float32Array, at: number, freq: number, level: number, seed: number): void {
  const length = Math.round(RATE / freq);
  const line = new Float32Array(length);
  const next = sequence(seed);
  for (let i = 0; i < length; i += 1) line[i] = next();
  // Soften the pick: a hard one is a click when heard backwards.
  for (let pass = 0; pass < 3; pass += 1) {
    for (let i = 0; i < length; i += 1) line[i] = (line[i] + line[(i + 1) % length]) / 2;
  }
  let i = 0;
  for (let s = at; s < out.length; s += 1) {
    const a = line[i];
    out[s] += a * level;
    line[i] = (a + line[(i + 1) % length]) * 0.5 * 0.9985;
    i = (i + 1) % length;
  }
}

/**
 * The swell: an open chord plucked in a room, then the whole thing turned round, so it
 * rises out of nothing through the room's tail and stops dead where the pluck was.
 */
async function swellBuffer(room: AudioBuffer): Promise<AudioBuffer | null> {
  const seconds = 1.5;
  const c = offline(seconds);
  if (!c) return null;
  const dry = c.createBuffer(1, Math.round(RATE * seconds), RATE);
  const data = dry.getChannelData(0);
  pluck(data, 0, ROOT * 1.5, 0.5, 11);
  pluck(data, Math.round(RATE * 0.03), ROOT * 2, 0.45, 23);
  pluck(data, Math.round(RATE * 0.06), ROOT * 3, 0.3, 37);
  // A breath of high air with it, like the sizzle of a cymbal.
  const air = sequence(0x2f6e2b1);
  let before = 0;
  for (let i = 0; i < data.length; i += 1) {
    const n = air();
    data[i] += (n - before) * 0.06 * Math.exp(-i / (RATE * 0.35));
    before = n;
  }
  const source = c.createBufferSource();
  source.buffer = dry;
  const wet = c.createConvolver();
  wet.buffer = room;
  const wetLevel = c.createGain();
  wetLevel.gain.value = 0.7;
  const dryLevel = c.createGain();
  dryLevel.gain.value = 0.5;
  source.connect(dryLevel).connect(c.destination);
  source.connect(wet).connect(wetLevel).connect(c.destination);
  source.start(0);
  const forward = await c.startRendering();
  let peak = 0;
  for (let ch = 0; ch < 2; ch += 1) {
    const d = forward.getChannelData(ch);
    d.reverse();
    for (let i = 0; i < d.length; i += 1) peak = Math.max(peak, Math.abs(d[i]));
  }
  const edge = Math.round(RATE * 0.012);
  for (let ch = 0; ch < 2; ch += 1) {
    const d = forward.getChannelData(ch);
    for (let i = 0; i < d.length; i += 1) {
      // Level it, and close the last few milliseconds so the stop is a stop and not a click.
      const out = Math.min(1, (d.length - i) / edge);
      d[i] = (d[i] / (peak || 1)) * out;
    }
  }
  return forward;
}

/** A curve that rounds off what is driven into it: the harder the drive, the more overtones. */
function rounded(drive: number): Float32Array<ArrayBuffer> {
  const curve = new Float32Array(2049);
  for (let i = 0; i < curve.length; i += 1) {
    const x = (i / (curve.length - 1)) * 2 - 1;
    curve[i] = Math.tanh(x * drive) / Math.tanh(drive);
  }
  return curve;
}

/** How long the rendered sound is, in seconds from the press. */
export function entrySoundLength(t: EntryTimeline): number {
  return t.fillAt / 1000 + 2.9;
}

/** Renders the whole sound for one cut: time 0 is the press, the hit is at `fillAt`. */
export async function renderEntrySound(
  t: EntryTimeline,
  variant: EntryVariant,
): Promise<AudioBuffer | null> {
  const c = offline(entrySoundLength(t));
  if (!c) return null;
  const full = variant === "launch";
  const hit = t.fillAt / 1000;
  const room = roomBuffer(c);
  const swell = await swellBuffer(room);

  const master = c.createGain();
  master.gain.value = full ? 0.44 : 0.4;
  const shaper = c.createWaveShaper();
  shaper.curve = rounded(1.4);
  const floor = c.createBiquadFilter();
  floor.type = "highpass";
  floor.frequency.value = 30;
  master.connect(shaper).connect(floor).connect(c.destination);
  const wet = c.createConvolver();
  wet.buffer = room;
  const wetFloor = c.createBiquadFilter();
  wetFloor.type = "highpass";
  wetFloor.frequency.value = 150;
  const wetLevel = c.createGain();
  wetLevel.gain.value = 0.3;
  wet.connect(wetFloor).connect(wetLevel).connect(master);

  /** A gain that is silent until its first scheduled value (a gain is otherwise 1 until then). */
  const voice = (send: number, pan = 0, into: AudioNode = master) => {
    const g = c.createGain();
    g.gain.value = 0;
    const p = c.createStereoPanner();
    p.pan.value = pan;
    g.connect(p).connect(into);
    if (send > 0) {
      const s = c.createGain();
      s.gain.value = send;
      p.connect(s).connect(wet);
    }
    return g;
  };
  /** One tone of a struck thing: up at once, dying away at its own rate. */
  const ring = (freq: number, level: number, at: number, dies: number, send: number) => {
    const osc = c.createOscillator();
    osc.type = "sine";
    osc.frequency.value = freq;
    const g = voice(send);
    g.gain.setValueAtTime(0.0001, at);
    g.gain.exponentialRampToValueAtTime(level, at + 0.002);
    g.gain.exponentialRampToValueAtTime(0.0001, at + dies);
    osc.connect(g);
    osc.start(at);
    osc.stop(at + dies + 0.02);
  };
  const noiseBuffer = c.createBuffer(1, RATE, RATE);
  {
    const d = noiseBuffer.getChannelData(0);
    const next = sequence(0x2f6e2b1);
    for (let i = 0; i < d.length; i += 1) d[i] = next();
  }
  const breath = (at: number, lasts: number, from: number, to: number, level: number, pan = 0) => {
    const src = c.createBufferSource();
    src.buffer = noiseBuffer;
    src.loop = true;
    const band = c.createBiquadFilter();
    band.type = "bandpass";
    band.Q.value = 1.4;
    band.frequency.setValueAtTime(from, at);
    band.frequency.exponentialRampToValueAtTime(to, at + lasts);
    const g = voice(0.4, pan);
    g.gain.setValueAtTime(0.0001, at);
    g.gain.exponentialRampToValueAtTime(level, at + lasts * 0.25);
    g.gain.exponentialRampToValueAtTime(0.0001, at + lasts);
    src.connect(band).connect(g);
    src.start(at);
    src.stop(at + lasts + 0.02);
  };

  // Nothing at the press, and nothing while the avatar travels: the sound begins as the
  // lines do. The swell is cut to its last part, from where the picture's columns start
  // to narrow, and ends just short of the hit.
  if (swell) {
    const linesAt = (t.appear + t.gather + t.rush * 0.2) / 1000;
    const ends = hit - DIP;
    const lasts = Math.min(swell.duration, ends - linesAt);
    const src = c.createBufferSource();
    src.buffer = swell;
    const g = c.createGain();
    g.gain.setValueAtTime(0, 0);
    g.gain.setValueAtTime(0, ends - lasts);
    g.gain.linearRampToValueAtTime(full ? 0.38 : 0.32, ends - lasts + lasts * 0.45);
    src.connect(g).connect(master);
    src.start(ends - lasts, swell.duration - lasts);
  }

  // The hit. First the knock: struck wood, its tones dying at their own rates, and the
  // click of the strike on top.
  breath(hit, 0.012, 3600, 2400, 0.22);
  ring(ROOT * 2, 0.36, hit, 0.2, 0.25);
  ring(ROOT * 2 * 2.4, 0.22, hit, 0.12, 0.25);
  ring(ROOT * 2 * 4.1, 0.1, hit, 0.06, 0.25);
  ring(ROOT * 2 * 6.3, 0.05, hit, 0.03, 0.25);

  // Under it the body, which is what a laptop can still give of a low hit: a tone falling
  // from 220 Hz to settle on 147 (measured: with the body an octave lower, eleven decibels
  // of the hit lay under 120 Hz, where a laptop is silent), driven so it carries overtones.
  const body = c.createOscillator();
  body.type = "sine";
  body.frequency.setValueAtTime(ROOT * 1.5, hit);
  body.frequency.exponentialRampToValueAtTime(ROOT, hit + 0.1);
  // The level is set before the drive, so the overtones fade with the tone instead of staying full.
  const pre = c.createGain();
  pre.gain.value = 0;
  pre.gain.setValueAtTime(0.0001, hit);
  pre.gain.exponentialRampToValueAtTime(1, hit + 0.004);
  pre.gain.exponentialRampToValueAtTime(0.03, hit + (full ? 0.75 : 0.55));
  pre.gain.linearRampToValueAtTime(0, hit + (full ? 0.85 : 0.65));
  const drive = c.createWaveShaper();
  drive.curve = rounded(2.6);
  const bodyLevel = c.createGain();
  bodyLevel.gain.value = full ? 0.4 : 0.32;
  body.connect(pre).connect(drive).connect(bodyLevel).connect(master);
  body.start(hit);
  body.stop(hit + 0.9);

  // The true bottom, for headphones and big speakers. Quiet: nothing rests on it.
  const sub = c.createOscillator();
  sub.type = "sine";
  sub.frequency.setValueAtTime(ROOT, hit);
  sub.frequency.exponentialRampToValueAtTime(ROOT * 0.5, hit + 0.06);
  sub.frequency.exponentialRampToValueAtTime(55, hit + 0.6);
  const subLevel = voice(0);
  subLevel.gain.setValueAtTime(0.0001, hit);
  subLevel.gain.exponentialRampToValueAtTime(0.22, hit + 0.008);
  subLevel.gain.exponentialRampToValueAtTime(0.0001, hit + 1.2);
  sub.connect(subLevel);
  sub.start(hit);
  sub.stop(hit + 1.25);

  // The bloom: D, A, E and F sharp, the third on top, each a pair of soft tones a hair
  // apart so the chord moves. It comes up just after the hit and rings out into the room.
  const bloomFilter = c.createBiquadFilter();
  bloomFilter.type = "lowpass";
  bloomFilter.frequency.value = 3000;
  bloomFilter.connect(master);
  const bloomFor = full ? 1.5 : 1.0;
  const bloom: [ratio: number, level: number, pan: number][] = [
    [2, 0.075, -0.25],
    [3, 0.06, 0.3],
    [4.5, 0.045, -0.45],
    [5, 0.04, 0.45],
  ];
  for (const [ratio, level, pan] of bloom) {
    const g = voice(0.9, pan, bloomFilter);
    g.gain.setValueAtTime(0.0001, hit + 0.02);
    g.gain.exponentialRampToValueAtTime(level, hit + 0.06);
    g.gain.exponentialRampToValueAtTime(level * 0.2, hit + 0.06 + bloomFor * 0.5);
    g.gain.linearRampToValueAtTime(0, hit + 0.06 + bloomFor);
    for (const detune of [-3, 3]) {
      const osc = c.createOscillator();
      osc.type = "triangle";
      osc.frequency.value = ROOT * ratio;
      osc.detune.value = detune;
      osc.connect(g);
      osc.start(hit);
      osc.stop(hit + bloomFor + 0.2);
    }
  }

  // The strands going by: two soft breaths of air, one on each side.
  const flight = t.flight / 1000;
  breath(hit + flight * 0.14, 0.3, 3600, 600, 0.03, -0.6);
  breath(hit + flight * 0.4, 0.3, 3200, 500, 0.025, 0.6);

  return c.startRendering();
}

let ctx: AudioContext | null = null;
const rendered = new Map<EntryVariant, AudioBuffer | null>();
const rendering = new Map<EntryVariant, Promise<void>>();

function audio(): AudioContext | null {
  if (typeof window === "undefined") return null;
  if (!ctx) {
    const Ctor: AudioCtor | undefined =
      window.AudioContext ??
      (window as unknown as { webkitAudioContext?: AudioCtor }).webkitAudioContext;
    if (!Ctor) return null;
    try {
      ctx = new Ctor();
    } catch {
      return null;
    }
  }
  if (ctx.state === "suspended") void ctx.resume().catch(() => {});
  return ctx;
}

/** Renders a cut's sound ahead of the press. Call it when the sound may soon be wanted. */
export function prepareEntrySound(t: EntryTimeline, variant: EntryVariant): void {
  if (rendered.has(variant) || rendering.has(variant)) return;
  rendering.set(
    variant,
    renderEntrySound(t, variant)
      .then((buffer) => void rendered.set(variant, buffer))
      .catch(() => void rendered.set(variant, null)),
  );
}

/**
 * Call from a press or a key, before the entry may be needed: a page may only start
 * sound from one, and a locked profile's entry starts after its PIN has been checked,
 * which is no longer the press.
 */
export function primeEntrySound(): void {
  audio();
}

// Past this the entry is too far along for its sound to start.
const LATEST_START = 0.7;

/**
 * Starts the sound, time 0 being this moment. If it is not rendered yet, or the audio
 * output is still waking, it joins at the point the entry has reached by then.
 */
export function playEntrySound(variant: EntryVariant): void {
  const c = audio();
  if (!c) return;
  const asked = performance.now();
  const start = async () => {
    await rendering.get(variant);
    if (c.state !== "running") await c.resume();
    const buffer = rendered.get(variant);
    const late = (performance.now() - asked) / 1000;
    if (!buffer || late > LATEST_START) return;
    const source = c.createBufferSource();
    source.buffer = buffer;
    source.connect(c.destination);
    source.start(c.currentTime + 0.005, late);
  };
  void start().catch(() => {
    // The entry is still seen, only not heard. A context that failed is not reused.
    if (ctx !== c) return;
    ctx = null;
    void c.close().catch(() => {});
  });
}
