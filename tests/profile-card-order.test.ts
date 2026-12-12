// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import {
  effectiveOrder,
  isCardHidden,
  isCardShown,
  sanitizeLayout,
  type CardKey,
} from "../src/lib/profile-card-layout.ts";

const ALL: CardKey[] = ["about", "badges", "activity"];

test("every present card survives the reorder exactly once", () => {
  const order = effectiveOrder({ order: ["activity", "about"] }, ALL);
  assert.equal(order.length, ALL.length);
  assert.equal(new Set(order).size, ALL.length);
  assert.deepEqual(order.slice(0, 2), ["activity", "about"]);
});

test("the owner still sees hidden cards while arranging them", () => {
  const layout = sanitizeLayout({ hidden: ["activity", "about"] });
  assert.equal(isCardHidden(layout, "activity"), true);
  assert.equal(isCardShown(layout, "activity", { arranging: true }), true);
  assert.equal(isCardShown(layout, "activity"), false);
  assert.equal(isCardShown(layout, "badges", { arranging: true }), true);
});

test("a layout saved with cards that no longer exist keeps the cards that do", () => {
  const layout = sanitizeLayout({
    order: [
      "comments",
      "ratings",
      "about",
      "canvas",
      "showcase",
      "favgames",
      "activity",
      "favmusic",
    ],
    hidden: ["comments", "favbooks", "activity"],
  });
  assert.deepEqual(layout, { order: ["about", "activity"], hidden: ["activity"] });
  assert.deepEqual(effectiveOrder(layout, ["about", "activity"]), ["about", "activity"]);
});
