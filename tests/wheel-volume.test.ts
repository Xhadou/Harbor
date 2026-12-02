// @ts-expect-error Node test types are outside browser config.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside browser config.
import test from "node:test";
import { GESTURE_GAP_MS, PX_PER_FULL_RANGE, WheelVolume } from "../src/lib/player/wheel-volume";

const ev = (deltaX: number, deltaY: number, timeStamp: number, inverted = false) => ({
  deltaX,
  deltaY,
  deltaMode: 0,
  inverted,
  timeStamp,
});

/** Runs a gesture of events 16 ms apart and returns the last volume. */
function gesture(
  w: WheelVolume,
  start: number,
  events: [number, number][],
  t0 = 0,
  inverted = false,
) {
  let v = start;
  events.forEach(([dx, dy], i) => {
    const next = w.feed(ev(dx, dy, t0 + i * 16, inverted), v, 1);
    if (next !== null) v = next;
  });
  return v;
}

test("a sideways swipe with vertical jitter only ever moves one way", () => {
  const w = new WheelVolume();
  let v = 0.5;
  const seen: number[] = [];
  for (let i = 0; i < 30; i++) {
    // Rightward, with the up/down noise a trackpad sends, including exact zeros.
    const next = w.feed(ev(6, [1, -1, 0, 2, -2][i % 5], i * 16), v, 1);
    if (next !== null) {
      seen.push(next);
      v = next;
    }
  }
  assert.ok(seen.length > 0);
  for (let i = 1; i < seen.length; i++) assert.ok(seen[i] >= seen[i - 1], `dropped at ${i}`);
  assert.ok(v > 0.5);
});

test("an event with no vertical movement does not lower the volume", () => {
  const w = new WheelVolume();
  assert.equal(
    gesture(w, 0.5, [
      [0, 0],
      [0, 0],
      [0, 0],
    ]),
    0.5,
  );
});

test("the change follows the distance scrolled, not the number of events", () => {
  const many = gesture(new WheelVolume(), 0.2, Array(40).fill([0, -2]));
  const few = gesture(new WheelVolume(), 0.2, Array(4).fill([0, -20]));
  const expected = 0.2 + 80 / PX_PER_FULL_RANGE;
  assert.ok(Math.abs(many - expected) < 0.02, `many ${many}`);
  assert.ok(Math.abs(few - expected) < 0.02, `few ${few}`);
});

test("up and right are louder, down and left quieter, natural scrolling or not", () => {
  const up = (inv: boolean) =>
    gesture(new WheelVolume(), 0.5, Array(10).fill([0, inv ? 8 : -8]), 0, inv);
  const right = (inv: boolean) =>
    gesture(new WheelVolume(), 0.5, Array(10).fill([inv ? -8 : 8, 0]), 0, inv);
  for (const inv of [false, true]) {
    assert.ok(up(inv) > 0.5, `up, inverted=${inv}`);
    assert.ok(right(inv) > 0.5, `right, inverted=${inv}`);
  }
  assert.ok(gesture(new WheelVolume(), 0.5, Array(10).fill([0, 8])) < 0.5);
  assert.ok(gesture(new WheelVolume(), 0.5, Array(10).fill([-8, 0])) < 0.5);
});

test("a new gesture after a pause may choose the other axis", () => {
  const w = new WheelVolume();
  const afterRight = gesture(w, 0.5, Array(10).fill([8, 1]));
  const afterDown = gesture(w, afterRight, Array(10).fill([1, 8]), 10 * 16 + GESTURE_GAP_MS + 50);
  assert.ok(afterRight > 0.5);
  assert.ok(afterDown < afterRight);
});

test("the volume stays within 0 and the maximum, and one huge event moves at most a tenth", () => {
  const w = new WheelVolume();
  assert.equal(w.feed(ev(0, -5000, 0), 0.5, 1), 0.6);
  assert.equal(gesture(new WheelVolume(), 0.95, Array(50).fill([0, -50])), 1);
  assert.equal(gesture(new WheelVolume(), 0.05, Array(50).fill([0, 50])), 0);
});

test("a gesture counts as running until it has paused", () => {
  const w = new WheelVolume();
  w.feed(ev(0, -10, 1000), 0.5, 1);
  assert.equal(w.active(1100), true);
  assert.equal(w.active(1000 + GESTURE_GAP_MS * 4), false);
});
