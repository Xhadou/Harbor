// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import {
  ENTRY_TIMELINES,
  PALETTE_SIZE,
  cameraAt,
  discDuration,
  discFrames,
  entryColor,
  entryPalette,
  lightAt,
  rushDepth,
} from "@/lib/profile-entry";

const both = [ENTRY_TIMELINES.launch, ENTRY_TIMELINES.switch];
const depth = rushDepth(102, 1900);

test("the launch entry fits in three seconds and the switch cut is shorter", () => {
  const { launch, switch: cut } = ENTRY_TIMELINES;
  assert.ok(launch.endAt <= 3000, `launch ends at ${launch.endAt}`);
  assert.ok(cut.endAt < launch.endAt * 0.65, `switch ends at ${cut.endAt}`);
});

test("the switch is made in the black, with time to draw before the black lifts", () => {
  for (const t of both) {
    assert.ok(t.commitAt >= t.coverIn, "not before the window is black");
    assert.equal(lightAt(t, depth, t.commitAt).cover, 1);
    assert.equal(lightAt(t, depth, t.fillAt).cover, 1);
    assert.ok(t.fillAt - t.commitAt >= 400, "the new profile's pages get time to draw");
    assert.ok(t.uncoverAt > t.fillAt && t.uncoverAt < t.endAt);
  }
});

test("it starts on the app as it was and ends on the app with nothing left over it", () => {
  for (const t of both) {
    const first = lightAt(t, depth, 0);
    assert.deepEqual(
      [first.cover, first.ignite, first.glow, first.flash, first.zoom],
      [0, 0, 0, 0, 0],
    );
    const last = lightAt(t, depth, t.endAt);
    assert.equal(last.cover, 0);
    assert.equal(last.light, 0);
  }
});

test("the camera never stops, never jumps and never goes back", () => {
  for (const t of both) {
    let before = cameraAt(t, depth, 0);
    let pace = 0;
    for (let ms = 8; ms <= t.endAt; ms += 8) {
      const now = cameraAt(t, depth, ms);
      const step = now - before;
      assert.ok(step >= 0, `back at ${ms}`);
      // Its pace changes a little each frame at most: no lurch where the push becomes the flight.
      if (ms > t.appear + t.gather + 16) assert.ok(Math.abs(step - pace) < 0.02, `lurch at ${ms}`);
      if (ms > t.fillAt) assert.ok(step > 0.02, `stalled at ${ms}`);
      pace = step;
      before = now;
    }
    assert.ok(
      Math.abs(cameraAt(t, depth, t.fillAt) - depth) < 1e-9,
      "among the strands at the hit",
    );
  }
});

test("the strands are out before the push, the flash is at the hit, the light dies last", () => {
  for (const t of both) {
    const start = t.appear + t.gather;
    assert.ok(lightAt(t, depth, start).ignite > 0, "already shooting as the push begins");
    assert.equal(lightAt(t, depth, start + t.rush * 0.4).ignite, 1);
    assert.equal(lightAt(t, depth, t.fillAt).flash, 1);
    assert.ok(lightAt(t, depth, t.fillAt + t.flight * 0.5).flash < 0.06);
    // The black is gone while there is still light crossing the app.
    const lifted = t.fillAt + t.flight * 0.5;
    assert.equal(lightAt(t, depth, lifted).cover, 0);
    assert.equal(lightAt(t, depth, lifted).light, 1);
  }
});

test("the picture turns into the strands in order: flare, columns drawn out, then narrowed", () => {
  for (const t of both) {
    const start = t.appear + t.gather;
    const at = (f: number) => lightAt(t, depth, start + t.rush * f);
    // Not drawn in the light before the push: the avatar's own copy is still travelling.
    assert.equal(lightAt(t, depth, start - 1).shown, 0);
    assert.equal(at(0).shown, 1);
    // The avatar's copy has handed over before the picture has changed much.
    const copy = discFrames(t, { x: 0, y: 0, size: 102 }, 1900, true);
    const gone = copy.find((f) => f.opacity === 0)!;
    const goneAt = gone.offset * discDuration(t);
    assert.ok(lightAt(t, depth, goneAt).comb === 0, "handed over while the picture is still whole");
    // Each step begins before the one before it has ended, and they end in order.
    assert.ok(at(0.1).flare > 0.5 && at(0.1).stretch < 0.1);
    assert.ok(at(0.22).stretch > 0.2 && at(0.22).comb > 0 && at(0.22).comb < 0.1);
    assert.equal(at(0.3).stretch, 1);
    assert.ok(at(0.38).comb > 0.5 && at(0.38).comb < 1);
    assert.equal(at(0.5).comb, 1);
    assert.equal(at(0.45).flare, 0);
    // The picture is only let go once it is all strands, and they keep its colours a while after.
    assert.equal(at(0.5).shown, 1);
    assert.equal(at(0.68).shown, 0);
    assert.ok(at(0.5).tint < 0.4);
    assert.equal(at(1).tint, 1);
    // And it is quick: the lines are there within half a second of the push beginning.
    assert.ok(t.rush * 0.5 <= 460);
  }
});

test("the avatar's copy starts on the avatar, grows with the camera and is gone before the hit", () => {
  for (const t of both) {
    const from = { x: -240, y: 60, size: 102 };
    const frames = discFrames(t, from, 1900);
    assert.equal(frames[0].offset, 0);
    assert.ok(Math.abs(frames[frames.length - 1].offset - 1) < 1e-9);
    for (let i = 1; i < frames.length; i += 1) {
      assert.ok(frames[i].offset > frames[i - 1].offset, "offsets rise");
      assert.ok(frames[i].size >= frames[i - 1].size - 1e-9, "it only grows");
      assert.ok(frames[i].size / frames[i - 1].size < 2, `step ${i}`);
    }
    const atHit = frames.find((f) => f.offset >= t.fillAt / discDuration(t))!;
    assert.equal(atHit.opacity, 0);
  }
  const launch = discFrames(ENTRY_TIMELINES.launch, { x: -240, y: 60, size: 102 }, 1900)[0];
  assert.deepEqual([launch.x, launch.y, launch.size, launch.opacity], [-240, 60, 102, 1]);
  assert.equal(discFrames(ENTRY_TIMELINES.switch, { x: 0, y: 0, size: 110 }, 1900)[0].opacity, 0);
});

test("the light is a small family of colours: the picture's own, or neighbours of the profile's", () => {
  const hue = ([r, g, b]: number[]) => {
    const max = Math.max(r, g, b);
    const d = max - Math.min(r, g, b);
    if (d === 0) return -1;
    const h = max === r ? ((g - b) / d) % 6 : max === g ? (b - r) / d + 2 : (r - g) / d + 4;
    return (h * 60 + 360) % 360;
  };
  const picture = entryPalette("#34d399", ["#d01818", "#1838d0"]);
  assert.equal(picture.length, PALETTE_SIZE);
  assert.ok(hue(picture[0]) < 20 || hue(picture[0]) > 340, "the picture's strongest colour first");
  assert.ok(hue(picture[1]) > 210 && hue(picture[1]) < 250);
  assert.ok(hue(picture[2]) > 140 && hue(picture[2]) < 175, "the profile's own among them");
  const own = entryPalette("#a78bfa", null);
  assert.equal(own.length, PALETTE_SIZE);
  const hues = own.slice(0, 5).map(hue);
  assert.ok(new Set(hues.map((h) => Math.round(h / 20))).size >= 3, "more than one colour");
  assert.ok(
    hues.every((h) => Math.abs(h - hues[0]) <= 60),
    "but neighbours, not a rainbow",
  );
  for (const c of [...picture, ...own]) {
    assert.ok(Math.max(...c) > 0.6, "bright enough to be light");
    assert.ok(c.every((v) => v >= 0 && v <= 1));
  }
  // Greys and unreadable entries in a picture give nothing; the profile's colours stand in.
  assert.deepEqual(entryPalette("#34d399", ["#808080", "zz"]), entryPalette("#34d399", null));
});

test("a colour that is not a hex colour falls back to the app's blue", () => {
  assert.equal(entryColor("#a78bfa"), "#a78bfa");
  assert.equal(entryColor("rebeccapurple"), "#60a5fa");
  assert.equal(entryColor(undefined), "#60a5fa");
  assert.deepEqual(entryPalette("nonsense"), entryPalette("#60a5fa"));
});
