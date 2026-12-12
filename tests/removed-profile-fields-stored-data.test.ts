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
