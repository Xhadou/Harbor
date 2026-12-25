import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import test from "node:test";

import { addDesktopEditionArgs } from "../scripts/tauri-args.mjs";
import { caught, FAULTS, judge } from "../scripts/windows-smoke.mjs";

const root = new URL("../", import.meta.url);
const read = (name) => readFileSync(new URL(name, root), "utf8");

function goodRun() {
  const names = [
    "play",
    "resize",
    "maximise",
    "unmaximise",
    "fullscreen",
    "leave-fullscreen",
    "restore",
  ];
  const sizes = { play: [1200, 700], maximise: [1920, 1040], fullscreen: [1920, 1080] };
  const steps = names.map((step, i) => {
    const [width, height] = sizes[step] ?? [1500, 850];
    return {
      step,
      timePos: 3 * (i + 1),
      vo: "gpu-next",
      width,
      height,
      maximized: step === "maximise",
      fullscreen: step === "fullscreen",
      frameMean: 120,
      frameSpread: 60,
      frameMotion: 8,
      controlsVisible: true,
      greenEdges: 4,
    };
  });
  steps.push({ step: "stop", timePos: null, vo: null, frameMean: 0, controlsVisible: true });
  return { screen: [1920, 1080], steps, error: null };
}

const spoiled = (change) => {
  const run = goodRun();
  for (const step of run.steps) if (step.step !== "stop") Object.assign(step, change);
  return judge(run);
};

test("a run that shows the video under the page passes", () => {
  assert.deepEqual(judge(goodRun()), []);
});

test("a hidden video and a covered page are each caught, and not taken for one another", () => {
  const hidden = spoiled({ frameMean: 0, frameSpread: 0, frameMotion: 0, greenEdges: 0 });
  const covered = spoiled({ controlsVisible: false });
  assert.equal(caught("video-hidden", hidden), true);
  assert.equal(caught("video-on-top", covered), true);
  assert.equal(caught("video-hidden", covered), false);
  assert.equal(caught("video-on-top", hidden), false);
  for (const fault of Object.keys(FAULTS)) assert.equal(caught(fault, judge(goodRun())), false);
});

test("a frozen, flat, misplaced or unaccelerated picture fails", () => {
  for (const change of [
    { frameMotion: 0 },
    { frameSpread: 1 },
    { greenEdges: 3 },
    { vo: "null" },
    { timePos: 5 },
    { timePos: null },
  ]) {
    assert.notEqual(spoiled(change).length, 0, JSON.stringify(change));
  }
});

test("a run that stops early, or leaves the picture behind, fails", () => {
  const short = goodRun();
  short.steps.splice(4);
  assert.notEqual(judge(short).length, 0);
  assert.notEqual(judge({ ...goodRun(), error: "mpv did not start" }).length, 0);
  const left = goodRun();
  left.steps.at(-1).frameMean = 90;
  assert.deepEqual(judge(left), ["stop: the picture is still there"]);
});

test("the smoke run can't be reached in a build people get", () => {
  const cargo = read("src-tauri/Cargo.toml");
  assert.match(cargo, /^smoke = \[\]$/m);
  assert.equal(cargo.match(/\bsmoke\b(?!\.rs)/g).length, 1, "another feature switches it on");
  assert.doesNotMatch(addDesktopEditionArgs(["build"]).join(" "), /smoke/);

  // A release build with the feature does not compile at all.
  const lib = read("src-tauri/src/lib.rs");
  assert.match(
    lib,
    /#\[cfg\(all\(feature = "smoke", not\(debug_assertions\)\)\)\]\s*compile_error!/,
  );
  // Without it, nothing outside the module mentions it.
  assert.match(lib, /#\[cfg\(all\(windows, feature = "smoke"\)\)\]\s*smoke::start\(/);
  for (const name of readdirSync(new URL("src-tauri/src/", root), { recursive: true })) {
    if (!name.endsWith(".rs") || /^smoke[./\\]/.test(name)) continue;
    const calls = read(`src-tauri/src/${name.replaceAll("\\", "/")}`).match(/\bsmoke::/g) ?? [];
    assert.equal(calls.length, name === "lib.rs" ? 1 : 0, name);
  }
});
