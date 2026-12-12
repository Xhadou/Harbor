// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

const usePlayerMedia = read("src/views/player/hooks/use-player-media.ts");
const engineSection = read("src/views/settings/player-panel/engine-section.tsx");
const defaults = read("src/lib/settings/defaults.ts");
const playerMpv = read("src/lib/player/mpv.ts");

test("subtitle surface follows the real embed state, including True HDR separate window", () => {
  assert.match(usePlayerMedia, /const videoInHarborWebview/);
  assert.match(usePlayerMedia, /settings\.playerHdrOpaqueWindow/);
  assert.match(usePlayerMedia, /const mpvNativeWindow/);
  // mpvNativeWindow must suppress Harbor's HTML overlay and mark mpv as rendering.
  assert.match(
    usePlayerMedia,
    /const subNativeRender =\s*hdrNativeSurface \|\|[\s\S]*subAssNative \|\|[\s\S]*mpvNativeWindow/,
  );
  assert.match(usePlayerMedia, /const suppressHtmlSubs = subNativeRender/);
});

test("embed toggle locks with an explanation when True HDR separate window is on", () => {
  assert.match(engineSection, /lockReason/);
  assert.match(engineSection, /settings\.playerHdrOpaqueWindow/);
  assert.match(engineSection, /cannot be embedded/);
});

test("cover-taskbar toggle and separate-window picker appear only for a separate window", () => {
  assert.match(engineSection, /Cover the taskbar/);
  assert.match(engineSection, /playerSeparateCoverTaskbar/);
  assert.match(engineSection, /\(!settings\.playerMpvEmbed \|\| settings\.playerHdrOpaqueWindow\)/);
});

test("display settings default to auto with taskbar covered", () => {
  assert.match(defaults, /bigPictureDisplay: AUTO_DISPLAY/);
  assert.match(defaults, /playerSeparateDisplay: AUTO_DISPLAY/);
  assert.match(defaults, /playerSeparateCoverTaskbar: true/);
});

test("separate display and cover-taskbar flow through to the mpv start args", () => {
  assert.match(playerMpv, /separateCoverTaskbar/);
  assert.match(playerMpv, /separateDisplay/);
});
