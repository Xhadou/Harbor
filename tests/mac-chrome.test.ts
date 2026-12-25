// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";

import {
  coerceDesktopSettings,
  macBindingLabel,
  desktopDefaultBinding,
  desktopFullscreenMode,
  desktopLayout,
} from "../src/lib/mac-chrome";

test("coerceDesktopSettings leaves other platforms alone", () => {
  const input = { heroFull: false };
  assert.equal(coerceDesktopSettings(input, "linux"), input);
});

test("coerceDesktopSettings keeps the same object when nothing changes", () => {
  const input = { heroFull: true, other: 1 };
  assert.equal(coerceDesktopSettings(input, "macos"), input);
});

test("desktopLayout forces sidebar on macOS", () => {
  assert.equal(desktopLayout("royal", "macos"), "sidebar");
  assert.equal(desktopLayout("royal", "linux"), "royal");
});

test("desktopFullscreenMode never strips the system frame on macOS", () => {
  assert.equal(desktopFullscreenMode("borderless", "macos"), "fullscreen");
  assert.equal(desktopFullscreenMode("maximized", "macos"), "maximized");
  assert.equal(desktopFullscreenMode("fullscreen", "macos"), "fullscreen");
  assert.equal(desktopFullscreenMode("borderless", "linux"), "borderless");
});

test("coerceDesktopSettings turns on the full-bleed hero on macOS when the setting exists", () => {
  const input = { heroFull: false };
  assert.deepEqual(coerceDesktopSettings(input, "macos"), { ...input, heroFull: true });
  assert.equal(coerceDesktopSettings(input, "linux"), input);
  const without = {};
  assert.equal("heroFull" in coerceDesktopSettings(without, "macos"), false);
});

test("coerceDesktopSettings opens title pages at the top once, then respects the switch", () => {
  const base = {};
  const first = coerceDesktopSettings({ ...base, resumeDetailScroll: true }, "macos");
  assert.equal(first.resumeDetailScroll, false);
  assert.equal((first as { _macDetailTopV1?: boolean })._macDetailTopV1, true);

  // The owner turns "reopen where I left it" back on; it stays on.
  const reopened = { ...first, resumeDetailScroll: true };
  assert.equal(coerceDesktopSettings(reopened, "macos"), reopened);

  const elsewhere = { ...base, resumeDetailScroll: true };
  assert.equal(coerceDesktopSettings(elsewhere, "linux"), elsewhere);
  assert.equal("resumeDetailScroll" in coerceDesktopSettings(base, "macos"), false);
});

test("coerceDesktopSettings puts a saved interface zoom back to 100% in Harbor's look only", () => {
  const zoomed = { uiScale: 0.8 };
  assert.equal(coerceDesktopSettings(zoomed, "macos").uiScale, 1);
  assert.equal(coerceDesktopSettings(zoomed, "linux"), zoomed);
  const plain = { uiScale: 1 };
  assert.equal(coerceDesktopSettings(plain, "macos"), plain);
});

test("desktopDefaultBinding gives each system its own keys", () => {
  assert.equal(desktopDefaultBinding("globalSettingsOpen", "ctrl+s", "macos"), "meta+,");
  assert.equal(desktopDefaultBinding("globalSettingsOpen", "ctrl+s", "windows"), "ctrl+,");
  assert.equal(desktopDefaultBinding("globalSettingsOpen", "ctrl+s", "linux"), "ctrl+s");
  assert.equal(desktopDefaultBinding("playerScreenLock", "ctrl+l", "windows"), "ctrl+l");
  // The Mac app has no interface zoom, so its shortcuts get no Command default.
  assert.equal(desktopDefaultBinding("globalUiScaleUp", "ctrl+=", "macos"), "ctrl+=");
  // Not in the table: Command+1 belongs to the Go menu, so this one stays.
  assert.equal(desktopDefaultBinding("playerAnime4kOn", "ctrl+1", "macos"), "ctrl+1");
  assert.equal(desktopDefaultBinding("playerPlayPause", "Space", "macos"), "Space");
});

test("macBindingLabel writes a binding the Mac way", () => {
  assert.equal(macBindingLabel(["meta", ","]), "\u2318,");
  assert.equal(macBindingLabel(["ctrl", "alt", "R"]), "\u2303\u2325R");
  assert.equal(macBindingLabel(["shift", "meta", "]"]), "\u21E7\u2318]");
  assert.equal(macBindingLabel(["Escape"]), "esc");
  assert.equal(macBindingLabel(["Space"]), "Space");
});
