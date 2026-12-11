// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import {
  PROFILE_UNSUPPORTED_PARTS,
  profileCards,
  profileStats,
} from "../src/views/profile/social-flags.ts";

test("the profile lists only the cards and stats the account service stores", () => {
  assert.equal(PROFILE_UNSUPPORTED_PARTS, false);
  assert.deepEqual(profileCards(), ["about", "activity"]);
  assert.ok(!profileStats().includes("badges"));
  assert.ok(profileStats().includes("friends"));
});
