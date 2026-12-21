import assert from "node:assert/strict";
import test from "node:test";
import { hookHarness } from "./helpers/hook-harness.ts";
import * as hotkeys from "../src/lib/hotkeys.ts";

type Feedback = { icon: string; title: string; value: string };

function keyboard(
  params: Record<string, unknown>,
  settings: Record<string, unknown> = {},
  editorOpen = { value: false },
) {
  const listeners: Array<(e: any) => void> = [];
  const window = {
    setTimeout: () => 0,
    clearTimeout() {},
    addEventListener: (type: string, fn: (e: any) => void) => {
      if (type === "keydown") listeners.push(fn);
    },
    removeEventListener() {},
  };
  const h = hookHarness(
    "src/views/player/hooks/use-keyboard-shortcuts.ts",
    "useKeyboardShortcuts",
    {
      "@/lib/player-prefs": { writePlayerPrefs() {} },
      "@/lib/player-volume": { writePlayerVolume() {} },
      "@/lib/hotkeys": {
        ...hotkeys,
        isPlayerHotkeyTarget: () => true,
        isTypingTarget: () => false,
      },
      "@/lib/platform": { isWindowsDesktop: () => true },
      "@/lib/player/rtx-video-policy": {
        isRtxHdrBlocked: () => false,
        isRtxVsrBlocked: () => false,
      },
      "@/lib/media-session": { mediaKeyGate: () => true },
      "@/lib/player/media-key-owner": { setVideoOwnsMediaKeys() {} },
      "@/lib/settings": {
        useSettings: () => ({ settings: { hotkeys: {}, ...settings }, update() {} }),
      },
      "@/lib/fullscreen-state": { isAnyFullscreen: async () => false, exitAnyFullscreen() {} },
      "@/lib/big-picture": { isBigPictureActive: () => false },
      "@/lib/player/leave-confirm": {
        getLeaveConfirm: () => ({ open: false }),
        openLeaveConfirm() {},
      },
      "@/lib/player/interaction-lock": { isPlayerInteractionLocked: () => false },
      "@/lib/player/hold-speed": { HOLD_SPEED_DELAY_MS: 300, holdSpeedRate: (r: number) => r * 2 },
      "@/lib/player/pause-trace": { tracePlayback() {} },
      "../player-utils": { round2: (n: number) => Math.round(n * 100) / 100 },
      "@/lib/seek-step": { slowSpeedToggleRate: () => 1, stepPlaybackRate: (r: number) => r },
      "@/lib/sfx": { SFX: { volumeChange() {} } },
      "@/lib/together/chat-history-dismiss": { dismissChatHistory: () => false },
      "@/components/player/transport/transport-utils": { fmtTime: (s: number) => `${s}s` },
      "@/lib/player/console": { togglePlayerConsole() {} },
      "@/lib/i18n": { useT: () => (key: string) => key },
      "@/lib/subtitles/track-label": { subtitleTrackLanguageLabel: (t: any) => t.lang },
    },
    {
      window,
      document: {
        querySelector: (s: string) =>
          s === "[data-layout-editor]" && editorOpen.value ? {} : null,
      },
    },
  );
  const shown: Feedback[] = [];
  h.render({
    bridgeRef: { current: { capabilities: () => ({ engine: "mpv" }) } },
    snap: { status: "playing", rate: 1, volume: 1, muted: false, durationSec: 100, subDelaySec: 0 },
    setShowStats() {},
    setShowShortcuts() {},
    showShortcuts: false,
    cycleSubtitles: () => undefined,
    onOsd: (f: Feedback) => shown.push(f),
    ...params,
  });
  const press = (key: string, init: Record<string, unknown> = {}) =>
    listeners.forEach((fn) =>
      fn({
        key,
        code: "",
        ctrlKey: false,
        shiftKey: false,
        altKey: false,
        metaKey: false,
        repeat: false,
        target: null,
        preventDefault() {},
        ...init,
      }),
    );
  return { press, shown };
}

test("subtitle keys name the track they reached, or Off", () => {
  const order = [{ lang: "English" }, null];
  const k = keyboard({ cycleSubtitles: () => order.shift() });
  k.press("s");
  k.press("S", { shiftKey: true });
  assert.deepEqual(k.shown, [
    { icon: "subtitles", title: "Subtitles", value: "English" },
    { icon: "subtitles-off", title: "Subtitles", value: "Off" },
  ]);
});

test("frame steps and the A-B loop keys confirm on screen", () => {
  const k = keyboard({ onFrameStep() {}, onLoopStart() {}, onLoopEnd() {}, onLoopClear() {} });
  k.press(">", { shiftKey: true });
  k.press("I", { shiftKey: true });
  k.press("O", { shiftKey: true });
  k.press("L", { shiftKey: true });
  assert.deepEqual(
    k.shown.map((f) => `${f.title}:${f.value}`),
    ["Next frame:", "A-B loop:Start set", "A-B loop:End set", "A-B loop:Off"],
  );
});

test("number-key jumps name the position they reached", () => {
  const seeks: number[] = [];
  const k = keyboard({ seekTo: (s: number) => seeks.push(s) });
  k.press("5", { code: "Digit5" });
  k.press("0", { code: "Digit0" });
  assert.deepEqual(seeks, [50, 0]);
  assert.deepEqual(k.shown, [
    { icon: "forward", title: "Position", value: "50s" },
    { icon: "start", title: "Position", value: "0s" },
  ]);
});

test("Ctrl+E opens the layout editor and player keys pause while it is open", () => {
  const editorOpen = { value: false };
  const calls: string[] = [];
  const k = keyboard(
    {
      onEditLayout: () => calls.push("edit"),
      cycleAudio: () => calls.push("audio"),
    },
    {},
    editorOpen,
  );
  k.press("e", { ctrlKey: true });
  editorOpen.value = true;
  k.press("d");
  k.press("e", { ctrlKey: true });
  editorOpen.value = false;
  k.press("d");
  assert.deepEqual(calls, ["edit", "audio"]);
});

test("nothing to cycle shows no card", () => {
  const k = keyboard({ cycleSubtitles: () => undefined });
  k.press("s");
  assert.deepEqual(k.shown, []);
});
