import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { hasHarborLook, type OsClass } from "../src/lib/platform.ts";
import {
  coerceDesktopSettings,
  desktopFullscreenMode,
  desktopLayout,
} from "../src/lib/mac-chrome.ts";

const EVERY_OS: OsClass[] = ["linux", "macos", "windows", "android", "web"];

/** The platform module as it answers in a browser previewing `os` (`dev.os`). */
async function previewing(os: string) {
  Object.defineProperty(globalThis, "localStorage", {
    configurable: true,
    value: { getItem: (key: string) => (key === "dev.os" ? os : null) },
  });
  const root = { dataset: {} as Record<string, string> };
  Object.defineProperty(globalThis, "document", {
    configurable: true,
    value: { documentElement: root },
  });
  // Each query is a fresh copy of the module: it reads the platform once.
  const platform = await import(`../src/lib/platform.ts?os=${os}`);
  return { platform, root };
}

test("Harbor's look is on the Mac and on Windows, and nowhere else", () => {
  assert.deepEqual(EVERY_OS.filter(hasHarborLook), ["macos", "windows"]);
});

test("a preview answers as the system it stands for", async () => {
  const cases = [
    { os: "macos", mac: true, windows: false, harbor: true, look: "harbor" },
    { os: "windows", mac: false, windows: true, harbor: true, look: "harbor" },
    { os: "linux", mac: false, windows: false, harbor: false, look: undefined },
  ];
  for (const { os, mac, windows, harbor, look } of cases) {
    const { platform, root } = await previewing(os);
    assert.equal(platform.isMacDesktop(), mac, os);
    assert.equal(platform.isWindowsDesktop(), windows, os);
    assert.equal(platform.isHarborDesktop(), harbor, os);
    platform.applyOsDataset();
    assert.equal(root.dataset.look, look, os);
  }
});

test("Windows is given the settings, layout and full screen the Mac is", () => {
  const input = { heroFull: false, resumeDetailScroll: true, uiScale: 1.25 };
  assert.deepEqual(coerceDesktopSettings(input, "windows"), coerceDesktopSettings(input, "macos"));
  assert.equal(coerceDesktopSettings(input, "linux"), input);
  assert.equal(desktopLayout("royal", "windows"), "sidebar");
  assert.equal(desktopFullscreenMode("borderless", "windows"), "fullscreen");
});

test("only what belongs to macOS alone is styled for macOS alone", () => {
  const css = readFileSync(new URL("../src/index.css", import.meta.url), "utf8");
  const own = css.split("\n").filter((line) => line.includes('data-os="macos"'));
  assert.deepEqual(own, ['html[data-os="macos"] [data-player-top="fullscreen"] {']);
});
