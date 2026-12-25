import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

type State = typeof import("../src/lib/fullscreen-state");
type Inhibit = typeof import("../src/views/player/hooks/use-power-inhibit");

function load<T>(file: string, mocks: Record<string, unknown>, globals: Record<string, unknown>) {
  const source = readFileSync(new URL(`../src/${file}`, import.meta.url), "utf8");
  const compiled = ts.transpileModule(source, {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const exports = {} as T;
  new Function("require", "exports", ...Object.keys(globals), compiled)(
    (id: string) => {
      assert.ok(id in mocks, id);
      return mocks[id];
    },
    exports,
    ...Object.values(globals),
  );
  return exports;
}

function fullscreen(windows: boolean) {
  const calls: string[] = [];
  let os = false;
  const state = load<State>(
    "lib/fullscreen-state.ts",
    {
      "@/lib/mac-chrome": { desktopFullscreenMode: (mode: string) => mode },
      "@/lib/platform": { isWindowsDesktop: () => windows, osClass: () => "" },
      "@/lib/settings/load": { loadStoredSettings: () => ({}) },
      "@tauri-apps/api/core": {
        invoke: async (command: string) => {
          calls.push(command);
          os = command === "window_fullscreen_enter";
        },
      },
      "@tauri-apps/api/window": {
        getCurrentWindow: () => ({
          isFullscreen: async () => os,
          setFullscreen: async (on: boolean) => {
            calls.push(`plain ${on}`);
            os = on;
          },
        }),
      },
    },
    { window: { __TAURI_INTERNALS__: {} }, document: { fullscreenElement: null } },
  );
  return { state, calls, fillScreen: () => (os = true) };
}

test("Escape and the button leave full screen the same way on Windows, whoever entered it", async () => {
  const h = fullscreen(true);
  await h.state.setWindowsFullscreen(true);
  assert.equal(h.state.getWindowFullscreen(), true, "the window's buttons know of it");
  await h.state.exitAnyFullscreen();
  assert.equal(h.state.getWindowFullscreen(), false);
  h.fillScreen();
  await h.state.exitAnyFullscreen();
  assert.deepEqual(h.calls, [
    "window_fullscreen_enter",
    "window_fullscreen_exit",
    "window_fullscreen_exit",
  ]);
  await h.state.exitAnyFullscreen();
  assert.equal(h.calls.length, 3, "nothing is asked of a window that isn't full screen");
});

test("a Mac keeps its own way out", async () => {
  const h = fullscreen(false);
  h.fillScreen();
  await h.state.exitAnyFullscreen();
  assert.deepEqual(h.calls, ["plain false"]);
});

test("asking to stay awake is never overtaken by an older request", async () => {
  const done: boolean[] = [];
  let effect: (() => () => void) | undefined;
  const { usePowerInhibit } = load<Inhibit>(
    "views/player/hooks/use-power-inhibit.ts",
    {
      react: { useEffect: (run: () => () => void) => (effect = run) },
      "@tauri-apps/api/core": {
        // The first request takes longest.
        invoke: async (_: string, { on }: { on: boolean }) => {
          await new Promise((resolve) => setTimeout(resolve, done.length === 0 ? 20 : 0));
          done.push(on);
        },
      },
    },
    {},
  );
  const start = (status: string) => {
    usePowerInhibit({ status } as Parameters<typeof usePowerInhibit>[0]);
    return effect!();
  };
  start("paused")();
  const leave = start("playing");
  await new Promise((resolve) => setTimeout(resolve, 60));
  assert.deepEqual(done, [false, false, true]);
  leave();
  await new Promise((resolve) => setTimeout(resolve, 10));
  assert.equal(done.at(-1), false);
});
