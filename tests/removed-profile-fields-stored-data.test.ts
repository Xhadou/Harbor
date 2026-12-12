// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { sanitizeLayout } from "../src/lib/profile-card-layout.ts";
import { parseStoredSettings } from "../src/lib/settings/load.ts";

test("settings saved while the Simkl and Letterboxd profile cards existed still load", () => {
  const { settings } = parseStoredSettings(
    JSON.stringify({ showSimklCard: true, showLetterboxdCard: true, volume: 73 }),
  );
  assert.equal(settings.volume, 73);
});

test("a card layout saved with the removed Collections card keeps its other cards", () => {
  assert.deepEqual(sanitizeLayout({ order: ["lists", "about", "activity"], hidden: ["lists"] }), {
    order: ["about", "activity"],
    hidden: [],
  });
});

test("settings saved with the removed hybrid title bar drop it and keep everything else", () => {
  const before = parseStoredSettings(JSON.stringify({ volume: 73 })).settings;
  const { settings } = parseStoredSettings(JSON.stringify({ hybridTitleBar: true, volume: 73 }));
  assert.equal("hybridTitleBar" in settings, false);
  assert.deepEqual(settings, before);
});

test("settings saved with the removed title bar choice drop it and keep everything else", () => {
  const before = parseStoredSettings(JSON.stringify({ volume: 73 })).settings;
  const { settings } = parseStoredSettings(
    JSON.stringify({ useNativeTitleBar: false, volume: 73 }),
  );
  assert.equal("useNativeTitleBar" in settings, false);
  assert.deepEqual(settings, before);
});

test("settings saved with the removed Identify song feature drop its keys and keep the rest", () => {
  const before = parseStoredSettings(JSON.stringify({ volume: 73 })).settings;
  const { settings } = parseStoredSettings(
    JSON.stringify({
      volume: 73,
      songIdEnabled: true,
      songIdProvider: "ai",
      songIdAiKey: "k",
      songIdAiModel: "gemini-3.6-flash",
      songCardStyle: "compact",
      songCardDetails: false,
      auddKey: "k",
      auddApiKey: "k",
    }),
  );
  for (const key of Object.keys(settings)) assert.equal(/^(song|audd)/.test(key), false, key);
  assert.deepEqual(settings, before);
});
