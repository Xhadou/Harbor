// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { updateNotes } from "../src/lib/updater/update-notes.ts";

test("the card lists what changed and leaves out how to install it", () => {
  const body = [
    "### Changed",
    "- **New installer window.** Drag **Harbor Mac** into Applications.",
    "",
    "**Download:** `harbor.dmg`. Open it.",
    "**Requirements:** Apple Silicon.",
    "SHA-256 `c0d0df8c`",
  ].join("\n");
  assert.deepEqual(updateNotes(body), ["New installer window. Drag Harbor Mac into Applications."]);
});

test("notes without a list keep their sentences, still without the install lines", () => {
  assert.deepEqual(
    updateNotes("## Fixes\nPlayback is smoother.\n\n**First launch:** open it.\nSHA-256 `ab`"),
    ["Playback is smoother."],
  );
  assert.deepEqual(updateNotes(null), []);
});
