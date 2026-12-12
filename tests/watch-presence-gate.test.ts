import assert from "node:assert/strict";
import test from "node:test";
import {
  createPresenceGate,
  PRESENCE_KEEPALIVE_MS,
  presenceKey,
} from "../src/lib/social/presence-gate.ts";

const MIN = 60_000;

function watching(positionSec: number, at: number, extra: Record<string, unknown> = {}) {
  return {
    kind: "watching" as const,
    title: "A Film",
    metaId: "tt1",
    durationSec: 7200,
    startedAt: 1,
    positionSec,
    positionAt: at,
    ...extra,
  };
}

test("the dedupe key ignores where in the film playback is", () => {
  assert.equal(presenceKey(watching(10, 100)), presenceKey(watching(5000, 9_999_999)));
  assert.notEqual(presenceKey(watching(10, 100)), presenceKey(watching(10, 100, { paused: true })));
  assert.notEqual(
    presenceKey(watching(10, 100)),
    presenceKey(watching(10, 100, { title: "Another" })),
  );
  assert.equal(presenceKey(null), "null");
});

test("a changed position alone sends nothing before the keep-alive is due", () => {
  const gate = createPresenceGate();
  assert.equal(gate.check(watching(0, 0), 0), true);
  for (let t = 30_000; t < PRESENCE_KEEPALIVE_MS; t += 30_000)
    assert.equal(gate.check(watching(t / 1000, t), t), false, `at ${t}`);
  assert.equal(gate.check(watching(300, PRESENCE_KEEPALIVE_MS), PRESENCE_KEEPALIVE_MS), true);
});

test("a pause, a resume, a title change and a stop each send at once", () => {
  const gate = createPresenceGate();
  assert.equal(gate.check(watching(0, 0), 0), true);
  assert.equal(gate.check(watching(20, 20_000, { paused: true }), 20_000), true);
  assert.equal(gate.check(watching(20, 25_000, { paused: true }), 25_000), false);
  assert.equal(gate.check(watching(20, 30_000), 30_000), true);
  assert.equal(gate.check(watching(0, 40_000, { title: "Next", sub: "S1 E2" }), 40_000), true);
  assert.equal(gate.check(null, 50_000), true);
  assert.equal(gate.check(null, 60_000), false);
});

test("a paused or absent state is not kept alive", () => {
  const gate = createPresenceGate();
  gate.check(watching(20, 0, { paused: true }), 0);
  assert.equal(gate.check(watching(20, 10 * MIN, { paused: true }), 10 * MIN), false);
  gate.check(null, 11 * MIN);
  assert.equal(gate.check(null, 30 * MIN), false);
});

test("nothing is sent to clear a presence that was never shared", () => {
  const gate = createPresenceGate();
  assert.equal(gate.check(null, 0), false);
  assert.equal(gate.check(null, 10 * MIN), false);
});

test("a failed send is tried again on the next check", () => {
  const gate = createPresenceGate();
  assert.equal(gate.check(watching(0, 0), 0), true);
  gate.failed();
  assert.equal(gate.check(watching(30, 30_000), 30_000), true);
});

test("a two-hour film sends far fewer than the service's 600 presence updates a day", () => {
  const gate = createPresenceGate();
  let sends = 0;
  const check = (p: ReturnType<typeof watching> | null, t: number) => {
    if (gate.check(p, t)) sends++;
  };
  // The player publishes every 30 s while playing; seeks publish extra updates.
  const end = 120 * MIN;
  for (let t = 0; t <= end; t += 30_000) {
    check(watching(t / 1000, t), t);
    if (t % (7 * MIN) === 0) check(watching(t / 1000 + 600, t + 1), t + 1);
  }
  check(null, end + 1);
  // First send, a keep-alive every 5 minutes, and the clearing send.
  assert.equal(sends, 1 + 120 / 5 + 1);
  assert.ok(sends < 600 / 10, `${sends} sends for one film`);
});

test("pausing for a break during a long film adds two sends, not a stream", () => {
  const gate = createPresenceGate();
  let sends = 0;
  const check = (p: ReturnType<typeof watching> | null, t: number) => {
    if (gate.check(p, t)) sends++;
  };
  for (let t = 0; t < 30 * MIN; t += 30_000) check(watching(t / 1000, t), t);
  const afterPlay = sends;
  for (let t = 30 * MIN; t < 50 * MIN; t += 30_000) check(watching(1800, t, { paused: true }), t);
  assert.equal(sends - afterPlay, 1);
  check(watching(1800, 50 * MIN), 50 * MIN);
  assert.equal(sends - afterPlay, 2);
});

test("a rate-limited send holds every check back until the wait is over, then sends the latest", () => {
  const gate = createPresenceGate();
  assert.equal(gate.check(watching(0, 0), 0), true);
  gate.failed(2 * MIN, 1000);
  assert.equal(gate.check(watching(30, 30_000), 30_000), false);
  assert.equal(gate.check(watching(30, 31_000, { paused: true }), 31_000), false);
  assert.equal(gate.check(watching(60, 2 * MIN + 999), 2 * MIN + 999), false);
  assert.equal(gate.check(watching(120, 2 * MIN + 1000), 2 * MIN + 1000), true);
});

test("a failure with no rate limit is retried at once, as before", () => {
  const gate = createPresenceGate();
  gate.check(watching(0, 0), 0);
  gate.failed(undefined, 1000);
  assert.equal(gate.check(watching(1, 1001), 1001), true);
});

test("the gate reports how long a rate-limit wait still has to run", () => {
  const gate = createPresenceGate();
  assert.equal(gate.blockedFor(0), 0);
  gate.check(watching(0, 0), 0);
  gate.failed(2 * MIN, 1000);
  assert.equal(gate.blockedFor(1000), 2 * MIN);
  assert.equal(gate.blockedFor(2 * MIN), 1000);
  assert.equal(gate.blockedFor(2 * MIN + 1000), 0);
  assert.equal(gate.blockedFor(10 * MIN), 0);
});
