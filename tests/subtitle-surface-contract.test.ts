// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

const usePlayerMedia = read("src/views/player/hooks/use-player-media.ts");

test("subtitle surface follows the real embed state", () => {
  assert.match(usePlayerMedia, /const subEmbed = engine === "mpv" && settings\.playerMpvEmbed/);
  assert.match(
    usePlayerMedia,
    /const mpvNativeWindow = engine === "mpv" && !settings\.playerMpvEmbed/,
  );
  // mpvNativeWindow must suppress Loaf's HTML overlay and mark mpv as rendering.
  assert.match(
    usePlayerMedia,
    /const subNativeRender =[\s\S]*subAssNative \|\|[\s\S]*mpvNativeWindow/,
  );
  assert.match(usePlayerMedia, /const suppressHtmlSubs = subNativeRender/);
});
