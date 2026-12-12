import assert from "node:assert/strict";
import test from "node:test";
import {
  fetchNotificationState,
  forgetMissingPollRoute,
  forgetPollBackoff,
  msUntilNextPoll,
  msUntilPollAllowed,
  pollIntervalMs,
  POLL_ACTIVE_MS,
  POLL_IDLE_MS,
  POLL_ROUTE_RETRY_MS,
  windowIsActive,
} from "../src/lib/social/notification-poll.ts";
import { RATE_LIMIT_DEFAULT_MS, RATE_LIMIT_MAX_MS } from "../src/lib/social/rate-limit.ts";

test("the poll runs every two minutes while the window is in use and every ten otherwise", () => {
  assert.equal(POLL_ACTIVE_MS, 2 * 60_000);
  assert.equal(POLL_IDLE_MS, 10 * 60_000);
  assert.equal(pollIntervalMs(true), POLL_ACTIVE_MS);
  assert.equal(pollIntervalMs(false), POLL_IDLE_MS);
});

test("a window is in use only when it is visible and focused", () => {
  assert.equal(windowIsActive({ hidden: false, hasFocus: () => true }), true);
  assert.equal(windowIsActive({ hidden: true, hasFocus: () => true }), false);
  assert.equal(windowIsActive({ hidden: false, hasFocus: () => false }), false);
});

test("the next poll waits out the interval since the last one", () => {
  assert.equal(msUntilNextPoll(0, 0, true), POLL_ACTIVE_MS);
  assert.equal(msUntilNextPoll(1000, 61_000, true), POLL_ACTIVE_MS - 60_000);
  assert.equal(msUntilNextPoll(1000, 61_000, false), POLL_IDLE_MS - 60_000);
  // Gone idle after a long gap: due now, never negative.
  assert.equal(msUntilNextPoll(0, 3 * POLL_IDLE_MS, false), 0);
  // A window that was idle and is active again: the shorter interval applies.
  assert.equal(msUntilNextPoll(0, POLL_ACTIVE_MS + 1, true), 0);
});

const note = { id: "n1", type: "badge-received", read: false, createdAt: 5, data: { name: "X" } };
const request = {
  edgeId: "e1",
  from: { handle: "sam", alias: "Sam" },
  createdAt: "2026-01-01",
};

function server(routes: Record<string, () => Response>) {
  const calls: string[] = [];
  const queries: string[] = [];
  const real = globalThis.fetch;
  globalThis.fetch = (async (input: unknown) => {
    const url = new URL(String(input));
    const path = url.pathname.replace(/^.*(?=\/social\/)/, "");
    calls.push(path);
    queries.push(url.search);
    const route = routes[path];
    return route ? route() : new Response(JSON.stringify({ error: "Not found" }), { status: 404 });
  }) as typeof fetch;
  return { calls, queries, restore: () => (globalThis.fetch = real) };
}

const ok = (body: unknown) => () => new Response(JSON.stringify(body), { status: 200 });

test("a server with the poll route answers in one call", async () => {
  forgetMissingPollRoute();
  const s = server({
    "/social/me/poll": ok({ notifications: [note], unread: 1, pending: [request] }),
  });
  try {
    const state = await fetchNotificationState();
    assert.deepEqual(s.calls, ["/social/me/poll"]);
    assert.equal(state.unread, 1);
    assert.equal(state.items.length, 1);
    assert.equal(state.items[0].id, "s:n1");
    assert.equal(state.pending[0].edgeId, "e1");
  } finally {
    s.restore();
  }
});

test("the poll says the window is in use only when it is", async () => {
  forgetMissingPollRoute();
  const s = server({ "/social/me/poll": ok({ notifications: [], unread: 0, pending: [] }) });
  try {
    await fetchNotificationState(undefined, 1, true);
    await fetchNotificationState(undefined, 2, false);
    await fetchNotificationState(undefined, 3);
    assert.deepEqual(s.queries, ["?active=1", "", ""]);
  } finally {
    s.restore();
  }
});

test("a 404 on the poll falls back to the two old calls and is remembered", async () => {
  forgetMissingPollRoute();
  const s = server({
    "/social/me/notifications": ok({ notifications: [note], unread: 1 }),
    "/social/friends/pending": ok({ pending: [request] }),
  });
  try {
    const first = await fetchNotificationState(undefined, 1000);
    assert.deepEqual(s.calls, [
      "/social/me/poll",
      "/social/me/notifications",
      "/social/friends/pending",
    ]);
    assert.equal(first.items.length, 1);
    assert.equal(first.pending.length, 1);

    s.calls.length = 0;
    await fetchNotificationState(undefined, 1000 + 2 * 60_000);
    await fetchNotificationState(undefined, 1000 + POLL_ROUTE_RETRY_MS - 1);
    assert.ok(!s.calls.includes("/social/me/poll"), s.calls.join(","));
    assert.equal(s.calls.length, 4);

    s.calls.length = 0;
    await fetchNotificationState(undefined, 1000 + POLL_ROUTE_RETRY_MS);
    assert.equal(s.calls[0], "/social/me/poll");
  } finally {
    s.restore();
  }
});

test("signing in again asks the poll route afresh", async () => {
  forgetMissingPollRoute();
  const s = server({
    "/social/me/notifications": ok({ notifications: [], unread: 0 }),
    "/social/friends/pending": ok({ pending: [] }),
  });
  try {
    await fetchNotificationState(undefined, 1);
    s.calls.length = 0;
    forgetMissingPollRoute();
    await fetchNotificationState(undefined, 2);
    assert.equal(s.calls[0], "/social/me/poll");
  } finally {
    s.restore();
  }
});

test("a failure that is not a 404 keeps the poll route and surfaces the error", async () => {
  forgetMissingPollRoute();
  const s = server({
    "/social/me/poll": () => new Response("{}", { status: 500 }),
  });
  try {
    await assert.rejects(() => fetchNotificationState(undefined, 1));
    s.calls.length = 0;
    await assert.rejects(() => fetchNotificationState(undefined, 2));
    assert.deepEqual(s.calls, ["/social/me/poll"]);
  } finally {
    s.restore();
  }
});

test("a 404 fallback whose notifications call fails keeps the previous list instead of an empty one", async () => {
  forgetMissingPollRoute();
  const s = server({
    "/social/me/notifications": () => new Response("{}", { status: 500 }),
    "/social/friends/pending": ok({ pending: [request] }),
  });
  try {
    await assert.rejects(() => fetchNotificationState(undefined, 1));
    // The poll route stays remembered as missing, so the next try goes straight to the old calls.
    s.calls.length = 0;
    await assert.rejects(() => fetchNotificationState(undefined, 2));
    assert.ok(!s.calls.includes("/social/me/poll"), s.calls.join(","));
  } finally {
    s.restore();
  }
});

test("a 404 fallback whose pending call fails answers without a pending list, so the shown one stays", async () => {
  forgetMissingPollRoute();
  const s = server({
    "/social/me/notifications": ok({ notifications: [note], unread: 1 }),
    "/social/friends/pending": () => new Response("{}", { status: 500 }),
  });
  try {
    const state = await fetchNotificationState(undefined, 1);
    assert.equal(state.items.length, 1);
    assert.equal(state.pending, null);
  } finally {
    s.restore();
  }
});

// A last poll so long ago that only a backoff can still be holding the next one.
const LONG_AGO = -10 * POLL_IDLE_MS;

const limited = (retryAfter?: string) => () =>
  new Response("{}", { status: 429, headers: retryAfter ? { "Retry-After": retryAfter } : {} });

test("a 429 on the poll backs off for the time asked, with no request until then", async () => {
  forgetMissingPollRoute();
  forgetPollBackoff();
  const s = server({ "/social/me/poll": limited("120") });
  try {
    await assert.rejects(() => fetchNotificationState(undefined, 10_000));
    assert.equal(s.calls.length, 1);
    assert.equal(msUntilPollAllowed(10_000, 70_000, true), 60_000);

    await assert.rejects(() => fetchNotificationState(undefined, 70_000));
    assert.equal(s.calls.length, 1, "no request while backing off");

    await assert.rejects(() => fetchNotificationState(undefined, 130_000));
    assert.equal(s.calls.length, 2, "asks again once the wait is over");
  } finally {
    forgetPollBackoff();
    s.restore();
  }
});

test("a 429 with no Retry-After waits the default, and an enormous one is capped at ten minutes", async () => {
  forgetMissingPollRoute();
  forgetPollBackoff();
  const s = server({ "/social/me/poll": limited() });
  try {
    await assert.rejects(() => fetchNotificationState(undefined, 0));
    assert.equal(msUntilPollAllowed(LONG_AGO, 0, true), RATE_LIMIT_DEFAULT_MS);
  } finally {
    s.restore();
  }
  forgetPollBackoff();
  const big = server({ "/social/me/poll": limited("999999") });
  try {
    await assert.rejects(() => fetchNotificationState(undefined, 0));
    assert.equal(msUntilPollAllowed(LONG_AGO, 0, true), RATE_LIMIT_MAX_MS);
  } finally {
    forgetPollBackoff();
    big.restore();
  }
});

test("a 429 on a fallback call also backs the poll off", async () => {
  forgetMissingPollRoute();
  forgetPollBackoff();
  const s = server({
    "/social/me/notifications": limited("30"),
    "/social/friends/pending": ok({ pending: [] }),
  });
  try {
    await assert.rejects(() => fetchNotificationState(undefined, 0));
    s.calls.length = 0;
    await assert.rejects(() => fetchNotificationState(undefined, 10_000));
    assert.deepEqual(s.calls, [], "no request while backing off");
  } finally {
    forgetPollBackoff();
    s.restore();
  }
});

test("a rate-limited pending call is not hidden behind an empty list", async () => {
  forgetMissingPollRoute();
  forgetPollBackoff();
  const s = server({
    "/social/me/notifications": ok({ notifications: [], unread: 0 }),
    "/social/friends/pending": limited("30"),
  });
  try {
    await assert.rejects(() => fetchNotificationState(undefined, 0));
    assert.equal(msUntilPollAllowed(LONG_AGO, 0, true), 30_000);
  } finally {
    forgetPollBackoff();
    s.restore();
  }
});

test("the wait for the next poll is the interval or the backoff, whichever is longer", () => {
  forgetPollBackoff();
  assert.equal(msUntilPollAllowed(0, 60_000, true), POLL_ACTIVE_MS - 60_000);
});
