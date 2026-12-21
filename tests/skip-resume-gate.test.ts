import assert from "node:assert/strict";
import test from "node:test";
import * as hotkeys from "../src/lib/hotkeys.ts";
import * as interactionLock from "../src/lib/player/interaction-lock.ts";
import { hookHarness } from "./helpers/hook-harness.ts";
import * as upNext from "../src/lib/player/up-next.ts";
import * as skippedOnce from "../src/lib/skip-intro/skipped-once.ts";

test("a valid zero-start intro waits for playback and remains skippable after resume resolves", () => {
  let position = 0;
  const skips: number[] = [];
  const segment = { kind: "intro", startSec: 0, endSec: 90, source: "chapters" };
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
      "@/lib/skip-intro": {
        activeSegment: (_segments: any, at: number) => (at < 90 ? segment : null),
      },
      "@/lib/skip-intro/skipped-once": skippedOnce,
      "@/lib/settings": {
        useSettings: () => ({
          settings: {
            autoSkipIntro: true,
            nextEpisodeLeadSec: 0,
            showSkipButton: true,
            skipButtonHideSec: 0,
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
  const args = {
    skipSegments: [segment],
    skipped: skippedOnce.skippedOnceFor(null, "tt1"),
    durationSec: 1800,
    hasNextEpisode: false,
    allowAutoSkip: false,
    autoPlay: true,
    onSkip: (sec: number) => skips.push(sec),
    onCountdownNext: () => {},
  };
  h.render(args);
  position = 1;
  h.render(args);
  assert.deepEqual(skips, [], "pending resume owns the seek");
  position = 0;
  args.allowAutoSkip = true;
  h.render(args);
  assert.deepEqual(skips, [], "a reset clock is not evidence playback started");
  position = 1;
  h.render(args);
  position = 2;
  h.render(args);
  assert.deepEqual(skips, [90], "valid zero-start intros still skip once");
});
