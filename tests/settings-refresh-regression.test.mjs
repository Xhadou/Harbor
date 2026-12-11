import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

test("subtitle FPS icon is registered and its bundled SVG exists", () => {
  const panel = readFileSync(
    new URL("../src/views/settings/icons-panel.tsx", import.meta.url),
    "utf8",
  );
  const asset = readFileSync(
    new URL("../public/player-icons/subtitle-fps.svg", import.meta.url),
    "utf8",
  );
  assert.match(panel, /"\/player-icons\/subtitle-fps.svg": "\/player-icons\/subtitle-fps.svg"/);
  assert.match(asset, /<svg\b/);
  assert.doesNotMatch(asset, /<script\b|onload=|<foreignObject\b/i);
});
