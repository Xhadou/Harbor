// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { shareFailure } from "../src/lib/social/collection-share.ts";

test("a refused send is told apart by what the service answered", () => {
  assert.equal(shareFailure({ status: 403, body: { error: "not_friends" } }), "not-friends");
  assert.equal(shareFailure({ status: 429, body: { error: "rate_limited" } }), "too-many");
  assert.equal(shareFailure({ status: 422, body: { error: "blocked_text" } }), "blocked");
  assert.equal(shareFailure({ status: 500 }), "unavailable");
  assert.equal(shareFailure(new Error("offline")), "unavailable");
  assert.equal(shareFailure(null), "unavailable");
});
