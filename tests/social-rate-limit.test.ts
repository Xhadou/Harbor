import assert from "node:assert/strict";
import test from "node:test";
import { socialGet } from "../src/lib/social/client.ts";
import {
  createRateLimitBackoff,
  rateLimitDelayOf,
  RATE_LIMIT_DEFAULT_MS,
  RATE_LIMIT_MAX_MS,
  retryAfterDelayMs,
} from "../src/lib/social/rate-limit.ts";

test("Retry-After is read as seconds or as a date, and a missing or unreadable one gets the default", () => {
  assert.equal(retryAfterDelayMs("30", 0), 30_000);
  assert.equal(retryAfterDelayMs(" 90 ", 0), 90_000);
  assert.equal(retryAfterDelayMs("Thu, 01 Jan 1970 00:02:00 GMT", 0), 120_000);
  assert.equal(retryAfterDelayMs("Thu, 01 Jan 1970 00:02:00 GMT", 60_000), 60_000);
  for (const bad of [null, undefined, "", "soon", "-5"])
    assert.equal(retryAfterDelayMs(bad, 0), RATE_LIMIT_DEFAULT_MS, String(bad));
});

test("the wait is never shorter than a second and never longer than ten minutes", () => {
  assert.equal(RATE_LIMIT_MAX_MS, 10 * 60_000);
  assert.equal(retryAfterDelayMs("0", 0), 1000);
  assert.equal(retryAfterDelayMs("86400", 0), RATE_LIMIT_MAX_MS);
  assert.equal(retryAfterDelayMs("Fri, 01 Jan 2100 00:00:00 GMT", 0), RATE_LIMIT_MAX_MS);
});

test("a backoff blocks until its time has passed and can be cleared", () => {
  const backoff = createRateLimitBackoff();
  assert.equal(backoff.remaining(0), 0);
  backoff.note(5000, 1000);
  assert.equal(backoff.remaining(1000), 5000);
  assert.equal(backoff.remaining(4000), 2000);
  assert.equal(backoff.remaining(6000), 0);
  backoff.note(5000, 10_000);
  backoff.clear();
  assert.equal(backoff.remaining(10_000), 0);
  // A shorter wait never cuts a longer one short.
  backoff.note(8000, 0);
  backoff.note(1000, 0);
  assert.equal(backoff.remaining(0), 8000);
});

test("a 429 from the service carries its Retry-After on the error", async () => {
  const real = globalThis.fetch;
  globalThis.fetch = (async () =>
    new Response("{}", { status: 429, headers: { "Retry-After": "45" } })) as typeof fetch;
  try {
    const error = await socialGet("/social/me/poll").catch((e: unknown) => e);
    assert.equal((error as { status?: number }).status, 429);
    assert.equal(rateLimitDelayOf(error), 45_000);
  } finally {
    globalThis.fetch = real;
  }
});

test("only a 429 counts as a rate limit", () => {
  assert.equal(rateLimitDelayOf(Object.assign(new Error("x"), { status: 500 })), null);
  assert.equal(rateLimitDelayOf(new Error("x")), null);
  assert.equal(rateLimitDelayOf(null), null);
  // A 429 with no Retry-After still backs off.
  assert.equal(rateLimitDelayOf({ status: 429 }), RATE_LIMIT_DEFAULT_MS);
});
