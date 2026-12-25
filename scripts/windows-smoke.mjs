/*
 * windows-smoke.mjs <harbor.exe> <clip> <out folder> [places | loader | fault]
 *
 * Runs a debug build that has the `smoke` feature (src-tauri/src/smoke.rs) and decides whether
 * the video really showed under the page: it judges photographs of the screen, not mpv's own.
 * `places` runs the other half: full screen, both small windows, and staying awake.
 * `loader` needs a demo build: the page's own player while a film is slow to begin.
 * With a fault, something is broken on purpose and the run must fail for the reason named here.
 */
import { spawn } from "node:child_process";
import { closeSync, mkdirSync, openSync, readFileSync, rmSync } from "node:fs";
import { join, resolve } from "node:path";
import { pathToFileURL } from "node:url";

const LIMIT_MS = 150_000;
const PLAYING = [
  "play",
  "resize",
  "maximise",
  "unmaximise",
  "fullscreen",
  "leave-fullscreen",
  "restore",
  "picture-in-picture",
  "leave-picture-in-picture",
];
// What is tried with the pointer. Close comes last and has to end Harbor by itself.
export const CHECKS = [
  "shell-over-video",
  "scroll-bar-drag",
  "edge-beside-scroll-bar",
  "maximise-button",
  "restore-button",
  "drag",
  "double-click",
  "double-click-back",
  "edge-resize",
  "minimise-button",
];

// What the other half (src-tauri/src/smoke/places.rs) has to have done.
export const PLACES = [
  "asleep-before",
  "awake-while-playing",
  "asleep-while-paused",
  "full-screen",
  "full-screen-from-maximised",
  "maximised-again",
  "resized",
  "resized-back",
  "resized-plays-on",
  "detached",
  "detached-back",
  "detached-plays-on",
  "detached-closed",
];

// The page's own player (src-tauri/src/smoke/loader.rs).
export const LOADER = ["loader-while-waiting", "never-black", "film-after-loader"];

const PARTS = {
  places: { wants: PLACES, passed: "every window is in its place" },
  loader: { wants: LOADER, passed: "the loading screen stays until the film shows" },
};

// What each fault must be caught by, in every step that plays.
export const FAULTS = {
  "video-hidden": "nothing but black in the middle",
  "video-on-top": "the page's control is not on top of the video",
};

/** What is wrong with one step in which the video plays. */
function problemsOf(step) {
  const problems = [];
  if (!step.uncovered) problems.push("another window covers Harbor");
  if (!["gpu", "gpu-next"].includes(step.vo)) problems.push(`video output is ${step.vo}`);
  if (step.frameMean < 20) problems.push("nothing but black in the middle");
  else if (step.frameSpread < 10) problems.push("one flat colour in the middle");
  if (step.frameMotion < 0.5) problems.push("the picture does not move");
  if (!step.controlsVisible) problems.push("the page's control is not on top of the video");
  if (step.greenEdges !== 4) {
    problems.push(`the video reaches ${step.greenEdges} of the window's 4 edges`);
  }
  return problems;
}

/** Everything wrong with a run, as "step: problem". An empty list is a pass. */
export function judge({ screen, steps, checks, error }) {
  const problems = error ? [`run: ${error}`] : [];
  const named = new Map(steps.map((step) => [step.step, step]));
  let last = 0;
  for (const name of PLAYING) {
    const step = named.get(name);
    if (!step) {
      problems.push(`${name}: missing`);
      continue;
    }
    for (const problem of problemsOf(step)) problems.push(`${name}: ${problem}`);
    if (!(step.timePos > last)) problems.push(`${name}: playback did not move on`);
    last = step.timePos ?? last;
  }

  const expect = (ok, problem) => {
    if (!ok) problems.push(problem);
  };
  const size = (name) => `${named.get(name)?.width}x${named.get(name)?.height}`;
  expect(size("resize") !== size("play"), "resize: the window kept its size");
  expect(named.get("maximise")?.maximized, "maximise: the window is not maximised");
  expect(named.get("fullscreen")?.fullscreen, "fullscreen: the window is not full screen");
  expect(size("fullscreen") === screen?.join("x"), "fullscreen: does not cover the screen");
  expect(size("leave-fullscreen") === size("resize"), "leave-fullscreen: another size than before");
  expect(size("restore") === size("resize"), "restore: another size than before");

  expect(
    size("picture-in-picture") !== size("restore"),
    "picture-in-picture: the window kept its size",
  );
  expect(
    size("leave-picture-in-picture") === size("restore"),
    "leave-picture-in-picture: another size than before",
  );

  const stop = named.get("stop");
  if (!stop) problems.push("stop: missing");
  else {
    expect(stop.uncovered, "stop: another window covers Harbor");
    expect(stop.frameMean < 5, "stop: the picture is still there");
    expect(stop.controlsVisible, "stop: the page is gone");
  }
  return [...problems, ...failed(CHECKS, checks)];
}

/** Which of these were not done, or not well, as "name: what was seen". */
function failed(names, checks) {
  return names.flatMap((name) => {
    const check = checks.find((one) => one.name === name);
    return check?.ok ? [] : [`${name}: ${check?.detail ?? "missing"}`];
  });
}

export function judgePart(part, { checks, error }) {
  return [...(error ? [`run: ${error}`] : []), ...failed(PARTS[part].wants, checks)];
}

/** Whether a run broken on purpose was caught by the right check in every playing step. */
export function caught(fault, problems) {
  return PLAYING.every((step) => problems.includes(`${step}: ${FAULTS[fault]}`));
}

function run(exe, clip, out, { fault, part } = {}) {
  rmSync(out, { recursive: true, force: true });
  mkdirSync(out, { recursive: true });
  const log = openSync(join(out, "harbor.log"), "w");
  const args = [`--smoke=${resolve(clip)}`, `--smoke-out=${resolve(out)}`];
  if (fault) args.push(`--smoke-fault=${fault}`);
  if (part) args.push(`--smoke-part=${part}`);
  return new Promise((done, fail) => {
    const child = spawn(resolve(exe), args, { stdio: ["ignore", log, log] });
    const timer = setTimeout(() => {
      child.kill();
      fail(new Error(`still running after ${LIMIT_MS / 1000} s`));
    }, LIMIT_MS);
    child.on("error", fail);
    child.on("exit", (code) => {
      clearTimeout(timer);
      closeSync(log);
      if (code === 0) done();
      else fail(new Error(`ended with code ${code}`));
    });
  });
}

async function main() {
  const [exe, clip, out, variant] = process.argv.slice(2);
  const part = variant in PARTS ? variant : undefined;
  const fault = part ? undefined : variant;
  if (!out || (fault && !(fault in FAULTS))) {
    throw new Error(
      "usage: windows-smoke.mjs <harbor.exe> <clip> <out folder> [places | loader | fault]",
    );
  }
  let ended;
  try {
    await run(exe, clip, out, { fault, part });
  } catch (error) {
    ended = error;
  }
  console.log(readFileSync(join(out, "harbor.log"), "utf8"));
  if (ended) throw ended;
  const report = JSON.parse(readFileSync(join(out, "result.json"), "utf8"));
  console.log("screen", report.screen?.join("x"));
  console.table(report.steps);
  console.table(report.checks);
  console.log("the film began, ms:", report.began);
  const problems = part ? judgePart(part, report) : judge(report);
  for (const problem of problems) console.log(`- ${problem}`);
  if (fault) {
    if (!caught(fault, problems)) throw new Error(`the check missed "${fault}"`);
    console.log(`[smoke] "${fault}" was noticed, as it should be`);
  } else if (problems.length > 0) {
    throw new Error(`${problems.length} problems`);
  } else {
    console.log(`[smoke] ${part ? PARTS[part].passed : "the video plays under the page"}`);
  }
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  main().catch((error) => {
    console.error(`[smoke] ${error.message}`);
    process.exit(1);
  });
}
