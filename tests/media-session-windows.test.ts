import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

type Session = typeof import("../src/lib/media-session");
type Focus = typeof import("../src/lib/media-session-windows");
type Call = { command: string; args?: Record<string, unknown> };
const settle = () => new Promise<void>((resolve) => setImmediate(resolve));

function deferred<T>() {
  let resolve!: (value: T) => void;
  const promise = new Promise<T>((yes) => {
    resolve = yes;
  });
  return { promise, resolve };
}

function fixture(
  options: {
    focused?: boolean;
    windows?: boolean;
    focusQuery?: Promise<boolean>;
    registration?: Promise<void>;
  } = {},
) {
  const calls: Call[] = [];
  const events = new Set<(event: { payload: { focused: boolean; minimized: boolean } }) => void>();
  let now = 1000;
  const mocks: Record<string, unknown> = {
    "@tauri-apps/api/core": {
      invoke: (command: string, args?: Record<string, unknown>) => {
        calls.push({ command, args });
        return Promise.resolve();
      },
    },
    "@tauri-apps/api/event": {
      listen: async (_name: string, handler: (event: any) => void) => {
        await options.registration;
        events.add(handler);
        return () => events.delete(handler);
      },
    },
    "@tauri-apps/api/window": {
      getCurrentWindow: () => ({
        isFocused: () => options.focusQuery ?? Promise.resolve(options.focused ?? true),
      }),
    },
    "@/lib/platform": { isWindowsDesktop: () => options.windows ?? true },
    "@/lib/player/interaction-lock": { isPlayerInteractionLocked: () => false },
  };
  const load = <T>(file: string): T => {
    const source = readFileSync(new URL(`../src/lib/${file}.ts`, import.meta.url), "utf8");
    const compiled = ts.transpileModule(source, {
      compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
    }).outputText;
    const exports = {} as T;
    new Function("require", "exports", "window", "document", "Date", compiled)(
      (id: string) => {
        assert.ok(id in mocks, id);
        return mocks[id];
      },
      exports,
      { __TAURI_INTERNALS__: {} },
      { hasFocus: () => options.focused ?? true },
      { now: () => now },
    );
    return exports;
  };
  const focus = load<Focus>("media-session-windows");
  mocks["@/lib/media-session-windows"] = focus;
  return {
    ...load<Session>("media-session"),
    start: focus.startMediaSessionWindowTracking,
    calls,
    focus: (focused: boolean, minimized = false) => {
      for (const handler of events) handler({ payload: { focused, minimized } });
    },
    advance: (ms = 1000) => {
      now += ms;
    },
    listeners: () => events.size,
  };
}

test("a video paused behind another window doesn't start from the media keys", async () => {
  const h = fixture();
  h.start();
  await settle();
  h.updateMediaControls(false, "Film", "", null, 180, 13);
  h.focus(false);
  assert.equal(h.mediaKeyGate(), false);
  h.focus(true, true);
  assert.equal(h.mediaKeyGate(), false, "nor while it is minimised");
  h.focus(true);
  assert.equal(h.mediaKeyGate(), true);
});

test("a click in the media panel starts a paused video from behind, but not one that is gone", async () => {
  const h = fixture();
  h.start();
  await settle();
  h.updateMediaControls(false, "Film", "", null, 180, 13);
  h.focus(false);
  assert.equal(h.mediaKeyGate(), false);
  assert.equal(h.mediaKeyGate(true), true);
  h.advance();
  h.clearMediaControls();
  assert.equal(h.mediaKeyGate(true), false);
});

test("a playing video answers the media keys from behind, and stays on the card once paused", async () => {
  const h = fixture();
  h.start();
  await settle();
  h.updateMediaControls(true, "Film", "", null, 180, 12);
  h.focus(false, true);
  assert.equal(h.mediaKeyGate(), true);
  h.updateMediaControls(false, "Film", "", null, 180, 13);
  await settle();
  assert.deepEqual(
    h.calls.map((call) => [call.command, call.args?.playing]),
    [
      ["media_controls_update", true],
      ["media_controls_update", false],
    ],
  );
});

test("the keys are not for Harbor while it has nothing on the card", async () => {
  const h = fixture();
  assert.equal(h.mediaKeyGate(), false);
  h.updateMediaControls(false, "Film", "", null, 90, 10);
  assert.equal(h.mediaKeyGate(), true);
  h.advance();
  h.clearMediaControls();
  h.focus(true);
  await settle();
  assert.equal(h.mediaKeyGate(), false);
  assert.deepEqual(
    h.calls.map((call) => call.command),
    ["media_controls_update", "media_controls_clear"],
  );
});

test("an unfocused start is known before the window says anything", () => {
  const h = fixture({ focused: false });
  h.updateMediaControls(false, "Film", "", null, 90, 25);
  assert.equal(h.mediaKeyGate(), false);
});

test("a late first answer about focus doesn't override a newer blur", async () => {
  const query = deferred<boolean>();
  const h = fixture({ focusQuery: query.promise });
  h.start();
  await settle();
  h.updateMediaControls(false, "Film", "", null, 90, 10);
  h.focus(false);
  query.resolve(true);
  await settle();
  assert.equal(h.mediaKeyGate(), false);
});

test("tracking stops both a registered listener and one still registering", async () => {
  const registration = deferred<void>();
  const h = fixture({ registration: registration.promise });
  h.start()();
  registration.resolve();
  await settle();
  assert.equal(h.listeners(), 0);
  const stop = h.start();
  await settle();
  assert.equal(h.listeners(), 1);
  stop();
  assert.equal(h.listeners(), 0);
});

test("a playing video repeats its position every five seconds, on Windows only", async () => {
  for (const [windows, updates] of [
    [true, 2],
    [false, 1],
  ] as const) {
    const h = fixture({ windows });
    h.updateMediaControls(true, "Film", "", null, 200, 10);
    h.advance(4_000);
    h.updateMediaControls(true, "Film", "", null, 200, 14);
    await settle();
    assert.equal(h.calls.length, 1, "an ordinary tick is not sent");
    h.advance(1_100);
    h.updateMediaControls(true, "Film", "", null, 200, 15.1);
    await settle();
    assert.equal(h.calls.length, updates);
  }
});

test("a Mac follows no focus and keeps taking the keys", async () => {
  const h = fixture({ windows: false, focused: false });
  h.start();
  await settle();
  assert.equal(h.listeners(), 0);
  h.updateMediaControls(false, "Film", "");
  assert.equal(h.mediaKeyGate(), true);
});
