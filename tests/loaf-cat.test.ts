// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import vm from "node:vm";
import { loafFigure } from "../src/lib/loaf/figure";
import { filmLight, loafCoat, mixedCoat, paintOf, SILVER_COAT } from "../src/lib/loaf/light";
import { LOAF_REST, loafPose, rideFrom, type LoafPose } from "../src/lib/loaf/scene";

// The drawing that was approved, as it is.
const study: any = { window: {} };
vm.createContext(study);
for (const file of ["marks", "rig", "scenes", "lit"])
  vm.runInContext(
    readFileSync(new URL(`../docs/identity/v2/${file}.js`, import.meta.url), "utf8"),
    study,
  );
const { LoafScenes, LoafRig, LoafLit } = study.window;
const SCENES = [
  ["loafing", 8.4],
  ["ride", 1.7],
] as const;

test("the cat moves as in the study", () => {
  for (const [scene, length] of SCENES)
    for (let t = 0.001; t < length; t += 0.05) {
      const theirs = LoafScenes.poseAt(scene, t);
      const ours = loafPose(scene, t);
      for (const key of Object.keys(LOAF_REST) as (keyof LoafPose)[])
        assert.ok(Math.abs(ours[key] - theirs[key]) < 1e-9, `${scene} ${t.toFixed(2)} ${key}`);
    }
});

test("the cat is drawn as in the study", () => {
  const paint = paintOf(loafCoat({ h: 25, k: 1 }));
  // The study's shadow and its counted clip names are not part of the page.
  const bare = (svg: string) =>
    svg
      .replace(/<ellipse[^>]*opacity="[^"]*"\/>\n/, "")
      .replaceAll("\n", "")
      .replaceAll(/h\d+/g, "cat")
      // The nose is written out, and what stands at 1 is left away.
      .replaceAll(/M4[56]\.?\d* 6\d[^"]*Z/g, "nose")
      .replaceAll(" scale(1) ", " ")
      .replaceAll(/translate\((-?\d+)\.0+\b/g, "translate($1");
  for (const [scene, length] of SCENES)
    for (let t = 0.001; t < length; t += 0.05)
      assert.equal(
        bare(loafFigure(loafPose(scene, t), paint, "cat")),
        bare(LoafRig.side(LoafScenes.poseAt(scene, t), paint)),
        `${scene} ${t.toFixed(2)}`,
      );
});

test("the cat takes the film's colour, and is silver without one", () => {
  const flat = (r: number, g: number, b: number) =>
    Array.from({ length: 24 * 20 }, () => [r, g, b, 255]).flat();
  for (const rgb of [
    [180, 30, 30],
    [30, 90, 160],
    [220, 190, 60],
    [70, 70, 70],
  ] as const) {
    const pixels = flat(...rgb);
    assert.deepEqual({ ...filmLight(pixels) }, { ...LoafLit.pick(pixels) });
    const theirs = LoafLit.tone(LoafLit.coat(LoafLit.pick(pixels)));
    const ours = paintOf(loafCoat(filmLight(pixels)));
    for (const part of Object.keys(ours) as (keyof typeof ours)[])
      assert.equal(ours[part], theirs[part]);
  }
  const red = loafCoat({ h: 25, k: 1 });
  assert.equal(mixedCoat(SILVER_COAT, red, 0), SILVER_COAT);
  assert.equal(mixedCoat(SILVER_COAT, red, 1), red);
});

test("the ride begins where the cat is", () => {
  const from = loafPose("loafing", 3.1);
  const ride = rideFrom(from);
  const first = ride(0);
  for (const key of Object.keys(LOAF_REST) as (keyof LoafPose)[])
    assert.ok(Math.abs(first[key] - from[key]) < 1e-6, key);
  assert.equal(ride(1.5).lid, loafPose("ride", 1.5).lid);
});
