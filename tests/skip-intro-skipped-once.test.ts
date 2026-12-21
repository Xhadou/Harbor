import assert from "node:assert/strict";
import test from "node:test";
import * as skippedOnce from "../src/lib/skip-intro/skipped-once.ts";
import * as hotkeys from "../src/lib/hotkeys.ts";
import * as interactionLock from "../src/lib/player/interaction-lock.ts";
import { hookHarness } from "./helpers/hook-harness.ts";
import * as upNext from "../src/lib/player/up-next.ts";

const { claimAutoSkip, markSkipped, skipKey, skippedOnceFor } = skippedOnce;

type Seg = {
  kind: "intro" | "outro" | "recap" | "ad";
  startSec: number;
  endSec: number;
  source: "skipdb";
};
const seg = (kind: Seg["kind"], startSec: number, endSec: number): Seg => ({
  kind,
  startSec,
  endSec,
  source: "skipdb",
});

test("a segment is keyed by kind, start and end", () => {
  assert.equal(skipKey(seg("intro", 60.2, 149.6)), "intro:60:150");
});

test("a segment is auto-skipped once, whichever object carries it", () => {
  const state = skippedOnceFor(null, "tt1|1|2");
  assert.equal(claimAutoSkip(state, seg("intro", 60, 150)), true);
  assert.equal(
    claimAutoSkip(state, seg("intro", 60, 150)),
    false,
    "a source update is no new segment",
  );
  assert.equal(claimAutoSkip(state, seg("recap", 0, 40)), true, "every segment is remembered");
  assert.equal(claimAutoSkip(state, seg("intro", 60, 150)), false);
  assert.equal(claimAutoSkip(state, seg("recap", 0, 40)), false);
});

test("a skip from the button counts as skipped", () => {
  const state = skippedOnceFor(null, "tt1|1|2");
  markSkipped(state, seg("intro", 60, 150));
  assert.equal(claimAutoSkip(state, seg("intro", 60, 150)), false);
});

test("the set lasts as long as the video and resets when it changes", () => {
  const first = skippedOnceFor(null, "tt1|1|2");
  claimAutoSkip(first, seg("intro", 60, 150));
  assert.equal(skippedOnceFor(first, "tt1|1|2"), first);
  const next = skippedOnceFor(first, "tt1|1|3");
  assert.notEqual(next, first);
  assert.equal(claimAutoSkip(next, seg("intro", 60, 150)), true);
});

function container(settings: Record<string, unknown>) {
  let position = 0;
  const skips: number[] = [];
  const active = (segments: Seg[], at: number) =>
    segments.find((s) => at >= s.startSec && at < s.endSec - 0.75) ?? null;
  const h = hookHarness(
    "src/views/player/skip-pill-container.tsx",
    "SkipPillContainer",
    {
      "react/jsx-runtime": {
        Fragment: "fragment",
        jsx: (_type: any, props: any) => props,
        jsxs: (_type: any, props: any) => props.children[0],
      },
      "@/lib/hotkeys": hotkeys,
      "@/lib/player/interaction-lock": interactionLock,
      "@/lib/player/playback-clock": { usePlaybackPosition: () => position },
      "@/lib/player/up-next": upNext,
      "@/components/player/skip-pill": { SkipPill() {}, UndoSkipPill() {} },
      "@/views/big-picture/player/bp-skip-pill": { BpSkipPill() {}, BpUndoSkipPill() {} },
      "@/lib/skip-intro": { activeSegment: active },
      "@/lib/skip-intro/skipped-once": skippedOnce,
      "@/lib/settings": {
        useSettings: () => ({
          settings: {
            autoSkipIntro: true,
            autoSkipRecap: true,
            nextEpisodeLeadSec: 0,
            skipButtonHideSec: 0,
            ...settings,
          },
        }),
      },
    },
    {
      window: {
        setTimeout: () => 0,
        clearTimeout() {},
        addEventListener() {},
        removeEventListener() {},
      },
    },
  );
  const args: Record<string, any> = {
    skipSegments: [seg("recap", 0, 40), seg("intro", 60, 150)],
    skipped: skippedOnceFor(null, "tt1|1|2"),
    durationSec: 2700,
    hasNextEpisode: false,
    allowAutoSkip: true,
    autoPlay: true,
    onCountdownNext: () => {},
    onSkip: (sec: number) => {
      skips.push(sec);
      position = sec;
    },
  };
  const at = (sec: number) => {
    position = sec;
    return h.render(args);
  };
  return { args, at, skips };
}

test("rewinding into a skipped recap shows the button and does not skip again", () => {
  const c = container({ showSkipButton: true });
  c.at(1);
  c.at(61);
  assert.deepEqual(c.skips, [40, 150]);
  const pill = c.at(10);
  assert.deepEqual(c.skips, [40, 150], "the recap stays watched once rewound into");
  assert.equal(pill.segment?.kind, "recap", "the button is offered instead");
  c.at(11);
  assert.deepEqual(c.skips, [40, 150]);
});

test("a later source update does not re-arm a skipped segment", () => {
  const c = container({ showSkipButton: true });
  c.at(61);
  assert.deepEqual(c.skips, [150]);
  c.args.skipSegments = [seg("recap", 0, 40), seg("intro", 60, 150)];
  c.at(100);
  assert.deepEqual(c.skips, [150]);
});

test("with the button off, rewinding into a skipped segment shows nothing", () => {
  const c = container({ showSkipButton: false });
  c.at(61);
  const pill = c.at(100);
  assert.deepEqual(c.skips, [150]);
  assert.equal(pill.segment, null);
});

test("pressing the button marks the segment skipped", () => {
  const c = container({ showSkipButton: true, autoSkipIntro: false });
  const pill = c.at(61);
  assert.deepEqual(c.skips, []);
  pill.onSkip();
  assert.deepEqual(c.skips, [150]);
  assert.equal(claimAutoSkip(c.args.skipped, seg("intro", 60, 150)), false);
});

test("a new video skips its segments again", () => {
  const c = container({ showSkipButton: true });
  c.at(61);
  c.args.skipped = skippedOnceFor(c.args.skipped, "tt1|1|3");
  c.at(62);
  assert.deepEqual(c.skips, [150, 150]);
});

test("a better source's timing of a segment already jumped is not jumped again", () => {
  const state = skippedOnceFor(null, "tt1|1|2");
  assert.equal(claimAutoSkip(state, seg("intro", 55, 140)), true);
  assert.equal(claimAutoSkip(state, seg("intro", 60, 150)), false, "the same intro, retimed");
  assert.equal(claimAutoSkip(state, seg("recap", 60, 150)), true, "another kind over it is new");
  assert.equal(claimAutoSkip(state, seg("intro", 150, 200)), true, "an intro after it is new");
});
