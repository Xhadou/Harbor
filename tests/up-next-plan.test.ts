import assert from "node:assert/strict";
import test from "node:test";
import { hookHarness } from "./helpers/hook-harness.ts";
import * as hotkeys from "../src/lib/hotkeys.ts";
import * as interactionLock from "../src/lib/player/interaction-lock.ts";
import * as upNext from "../src/lib/player/up-next.ts";
import { mergeSkipSources } from "../src/lib/skip-intro/merge.ts";
import * as skippedOnce from "../src/lib/skip-intro/skipped-once.ts";

const { nextEpisodeLead, upNextFrom, upNextPlan, upNextSecondsLeft } = upNext;

type Kind = "intro" | "outro" | "recap" | "ad";
const seg = (kind: Kind, startSec: number, endSec: number) => ({
  kind,
  startSec,
  endSec,
  source: "chapters" as const,
});

const FILE = 1500;
const LEAD = nextEpisodeLead(-1, FILE);
const plan = (over: Partial<Parameters<typeof upNextPlan>[0]> = {}) =>
  upNextPlan({
    segments: [],
    durationSec: FILE,
    leadSec: LEAD,
    hasNext: true,
    autoPlay: true,
    autoSkipOutro: false,
    ...over,
  });

test("the lead is off at 0, the setting when set, else 4% of the length in 15..45 s", () => {
  assert.equal(LEAD, 45);
  assert.equal(nextEpisodeLead(0, FILE), 0);
  assert.equal(nextEpisodeLead(90, FILE), 90);
  assert.equal(nextEpisodeLead(-1, 600), 24);
  assert.equal(nextEpisodeLead(-1, 200), 15);
});

test("credits outside the lead bring the card at their start", () => {
  assert.deepEqual(plan({ segments: [seg("outro", 1200, 1500)] }), {
    showAtSec: 1200,
    countdownSec: 45,
    atCredits: true,
  });
});

test("credits inside the lead, or none, bring the card at the lead", () => {
  assert.deepEqual(plan({ segments: [seg("outro", 1470, 1500)] }), {
    showAtSec: 1455,
    countdownSec: 45,
    atCredits: false,
  });
  assert.deepEqual(plan(), { showAtSec: 1455, countdownSec: 45, atCredits: false });
  assert.deepEqual(plan({ segments: [seg("intro", 60, 150)] }), {
    showAtSec: 1455,
    countdownSec: 45,
    atCredits: false,
  });
});

test("no card with the prompt off, for a stub, or without a next episode", () => {
  assert.equal(plan({ leadSec: 0, segments: [seg("outro", 1200, 1500)] }), null);
  assert.equal(plan({ durationSec: 120, leadSec: nextEpisodeLead(-1, 120) }), null);
  assert.equal(plan({ durationSec: 0 }), null);
  assert.equal(plan({ hasNext: false, segments: [seg("outro", 1200, 1500)] }), null);
});

test("auto-play off gives the card no countdown", () => {
  assert.deepEqual(plan({ autoPlay: false, segments: [seg("outro", 1200, 1500)] }), {
    showAtSec: 1200,
    countdownSec: null,
    atCredits: true,
  });
});

test("auto-skip credits shortens the countdown to 5 s only at a real credits start", () => {
  assert.equal(
    plan({ autoSkipOutro: true, segments: [seg("outro", 1200, 1500)] })?.countdownSec,
    5,
  );
  assert.equal(plan({ autoSkipOutro: true })?.countdownSec, 45);
  assert.equal(
    plan({ autoSkipOutro: true, segments: [seg("outro", 1470, 1500)] })?.countdownSec,
    45,
  );
});

test("near the end of a short file, the lead decides and the file end caps the seconds", () => {
  // 1200 s credits in a 1230 s file are already inside a 45 s lead.
  const p = plan({ durationSec: 1230, segments: [seg("outro", 1200, 1230)] });
  assert.deepEqual(p, { showAtSec: 1185, countdownSec: 45, atCredits: false });
  assert.equal(
    upNextSecondsLeft({ showAtSec: 1200, countdownSec: 45, atCredits: true }, 1200, 1230),
    30,
  );
});

test("the seconds left run down from the countdown and stop at 0", () => {
  const p = { showAtSec: 1200, countdownSec: 45, atCredits: true };
  assert.equal(upNextSecondsLeft(p, 1200, FILE), 45);
  assert.equal(upNextSecondsLeft(p, 1210, FILE), 35);
  assert.equal(upNextSecondsLeft(p, 1300, FILE), 0);
  assert.equal(upNextSecondsLeft({ ...p, countdownSec: null }, 1210, FILE), null);
});

test("a card first seen past its mark counts from where it came up", () => {
  const p = { showAtSec: 1200, countdownSec: 45, atCredits: true };
  assert.equal(upNextFrom(p, 1200), p);
  assert.equal(upNextFrom(p, 1201), p, "playing through the mark is not a late arrival");
  assert.equal(upNextSecondsLeft(upNextFrom(p, 1300), 1300, FILE), 45);
  assert.equal(upNextSecondsLeft(upNextFrom(p, 1300), 1310, FILE), 35);
});

test("review 1: credits in the first half never bring the card before 50%", () => {
  const merged = mergeSkipSources({ durationSec: FILE, chapters: [seg("outro", 600, 1500)] });
  assert.deepEqual(merged, [], "the merge drops them");
  assert.equal(plan({ segments: merged })?.showAtSec, 1455);
  assert.equal(plan({ segments: [seg("outro", 600, 1500)] })?.showAtSec, 1455, "so does the plan");
});

test("review 4: auto-play off with auto-skip credits keeps the card and never counts", () => {
  assert.deepEqual(
    plan({ autoPlay: false, autoSkipOutro: true, segments: [seg("outro", 1200, 1500)] }),
    { showAtSec: 1200, countdownSec: null, atCredits: true },
  );
});

test("review 5: auto-skip credits with no next episode has no card to defer to", () => {
  assert.equal(
    plan({ hasNext: false, autoSkipOutro: true, segments: [seg("outro", 1200, 1500)] }),
    null,
  );
});

const NEXT = { id: "tt1:1:3", season: 1, episode: 3, name: "Three" };

function container(settings: Record<string, unknown> = {}) {
  let position = 0;
  const skips: number[] = [];
  const fired: string[] = [];
  const active = (segments: ReturnType<typeof seg>[], at: number) =>
    segments.find((s) => at >= s.startSec && at < s.endSec - 0.75) ?? null;
  const mount = () =>
    hookHarness(
      "src/views/player/skip-pill-container.tsx",
      "SkipPillContainer",
      {
        "react/jsx-runtime": {
          jsx: (_type: any, props: any) => props,
          // The pill's props; Undo is tested in skip-undo.test.ts.
          jsxs: (_type: any, props: any) => props.children[0],
        },
        "@/lib/player/playback-clock": {
          usePlaybackPosition: () => position,
          getPlaybackPosition: () => position,
        },
        "@/lib/player/up-next": upNext,
        "@/components/player/skip-pill": { SkipPill() {}, UndoSkipPill() {} },
        "@/views/big-picture/player/bp-skip-pill": { BpSkipPill() {}, BpUndoSkipPill() {} },
        "@/lib/hotkeys": hotkeys,
        "@/lib/player/interaction-lock": interactionLock,
        "@/lib/skip-intro": { activeSegment: active },
        "@/lib/skip-intro/skipped-once": skippedOnce,
        "@/lib/settings": {
          useSettings: () => ({
            settings: {
              autoSkipOutro: true,
              nextEpisodeLeadSec: -1,
              showSkipButton: true,
              skipButtonHideSec: 0,
              ...settings,
            },
          }),
        },
      },
      {
        window: {
          addEventListener() {},
          removeEventListener() {},
          setTimeout: () => 0,
          clearTimeout() {},
        },
      },
    );
  let h = mount();
  const args: Record<string, any> = {
    skipSegments: [seg("outro", 1200, 1500)],
    skipped: skippedOnce.skippedOnceFor(null, "tt1|1|2"),
    durationSec: FILE,
    hasNextEpisode: true,
    hasNextEpDisplay: true,
    nextEp: NEXT,
    visible: true,
    allowAutoSkip: true,
    autoPlay: true,
    onSkip: (sec: number) => {
      skips.push(sec);
      position = sec;
    },
    onNextEpisode: () => fired.push("play now"),
    onCountdownNext: () => fired.push("countdown"),
    onCancelAutoNext: () => {
      args.hasNextEpDisplay = false;
      args.nextEp = null;
    },
  };
  const at = (sec: number) => {
    position = sec;
    return h.render(args);
  };
  const remount = () => {
    h.unmount();
    h = mount();
  };
  return { args, at, skips, fired, remount };
}

test("the card comes with the credits and starts the next episode at zero, once", () => {
  const c = container({ autoSkipOutro: false });
  assert.equal(c.at(1100).segment, null);
  const pill = c.at(1201);
  assert.equal(pill.segment?.kind, "outro");
  assert.equal(pill.hasNextEp, true);
  assert.equal(pill.countdownSec, 45);
  assert.equal(pill.secondsLeft, 44);
  c.at(1245);
  assert.deepEqual(c.fired, ["countdown"]);
  c.at(1246);
  assert.deepEqual(c.fired, ["countdown"]);
  assert.deepEqual(c.skips, [], "the credits are never skipped blind");
});

test("auto-skip credits with a next episode counts 5 s and never seeks", () => {
  const c = container();
  assert.equal(c.at(1201).countdownSec, 5);
  c.at(1203);
  assert.deepEqual(c.fired, []);
  c.at(1205);
  assert.deepEqual(c.fired, ["countdown"]);
  assert.deepEqual(c.skips, []);
});

test("a seek past the countdown shows the card counting from there", () => {
  const c = container({ autoSkipOutro: false });
  c.at(1100);
  assert.equal(c.at(1300).secondsLeft, 45);
  assert.deepEqual(c.fired, []);
  c.at(1345);
  assert.deepEqual(c.fired, ["countdown"]);
});

test("review 2: after Keep watching a seek back and forth never brings the card again", () => {
  const c = container();
  c.at(1201).onCancelAutoNext();
  const after = c.at(1202);
  assert.notEqual(after.hasNextEp, true, "the card is gone");
  c.at(1100);
  c.at(1201);
  const again = c.at(1260);
  assert.notEqual(again.hasNextEp, true);
  assert.deepEqual(c.fired, []);
  assert.deepEqual(c.skips, [], "Keep watching means the credits play");
});

test("Keep watching holds through a stream switch that resets the player's cancel", () => {
  const c = container({ autoSkipOutro: false });
  c.at(1201).onCancelAutoNext();
  c.remount();
  c.args.hasNextEpDisplay = true;
  c.args.nextEp = NEXT;
  const after = c.at(1210);
  assert.notEqual(after.hasNextEp, true);
  c.at(1300);
  assert.deepEqual(c.fired, []);
});

test("review 3: a remount or a stream switch mid-credits never fires twice", () => {
  const c = container({ autoSkipOutro: false });
  c.at(1201);
  c.at(1245);
  assert.deepEqual(c.fired, ["countdown"]);
  c.remount();
  c.args.skipped = skippedOnce.skippedOnceFor(c.args.skipped, "tt1|1|2");
  c.at(1246);
  c.at(1250);
  assert.deepEqual(c.fired, ["countdown"]);
});

test("review 4: auto-play off with auto-skip credits shows the card, no countdown, no seek", () => {
  const c = container();
  c.args.autoPlay = false;
  const pill = c.at(1201);
  assert.equal(pill.segment?.kind, "outro");
  assert.equal(pill.hasNextEp, true);
  assert.equal(pill.countdownSec, null);
  assert.equal(pill.secondsLeft, null);
  c.at(1400);
  c.at(1499);
  assert.deepEqual(c.skips, []);
  assert.deepEqual(c.fired, []);
});

test("review 5: auto-skip credits with no next episode seeks to their end as before", () => {
  const c = container();
  c.args.hasNextEpisode = false;
  c.args.hasNextEpDisplay = false;
  c.args.nextEp = null;
  c.args.skipSegments = [seg("outro", 1200, 1440)];
  c.at(1201);
  assert.deepEqual(c.skips, [1440]);
  assert.deepEqual(c.fired, []);
});

test("an intro timing overlapping the card never shows its pill over it", () => {
  const c = container({ autoSkipOutro: false, autoSkipIntro: false });
  c.args.skipSegments = [seg("intro", 1450, 1480)];
  const pill = c.at(1460);
  assert.equal(pill.segment?.kind, "outro");
  assert.equal(pill.hasNextEp, true);
});
