// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";

type Scheduler = typeof import("../src/lib/profile-sync/scheduler.ts");
type Outcome = { ok: true; accepted: number; rejected: number } | { ok: false; reason: string };

/** The scheduler over a fake clock: every timer it sets is recorded, none fires by itself. */
function load(
  outcomes: Outcome[],
  options: { lastPullAt?: () => number; pulls?: Outcome[]; queued?: () => number } = {},
) {
  const timers: number[] = [];
  const live = new Map<number, () => void>();
  const listeners = new Map<string, () => void>();
  const calls = { pull: 0 };
  const document = { visibilityState: "visible" };
  const window = {
    setTimeout: (fn: () => void, delay: number) => {
      timers.push(delay);
      live.set(timers.length, fn);
      return timers.length;
    },
    clearTimeout: (id: number) => void live.delete(id),
    addEventListener: (name: string, fn: () => void) => void listeners.set(name, fn),
    removeEventListener: () => {},
  };
  const mocks: Record<string, unknown> = {
    "@/lib/active-profile-id": { activeProfileId: () => "p1" },
    "@/lib/theme-auth": { subscribeAuthor: () => () => {} },
    "./engine": {
      rateLimitRemaining: () => 0,
      runPull: async () => {
        calls.pull += 1;
        return options.pulls?.shift() ?? { ok: false, reason: "auth" };
      },
      runPush: async () => outcomes.shift() ?? { ok: true, accepted: 0, rejected: 0 },
    },
    "./id-map": { syncIdFor: (id: string) => `s-${id}` },
    "./parked": { clearParked: () => {}, readParked: () => null },
    "./queue": {
      enqueueClear: () => {},
      enqueueDirty: () => {},
      queueSize: options.queued ?? (() => 0),
      queuedSince: () => null,
    },
    "./revs": { lastPullAt: options.lastPullAt ?? (() => 0) },
    "./roster-section": { registerRosterSection: () => {} },
    "./sections": {
      docKey: (section: string, scope: string) => `${scope}:${section}`,
      isAccountSection: () => false,
      sectionAdapter: () => null,
    },
    "./status": { patchSyncStatus: () => {} },
    "./types": { ACCOUNT_SCOPE: "account" },
  };
  const output = ts.transpileModule(
    readFileSync(new URL("../src/lib/profile-sync/scheduler.ts", import.meta.url), "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const module = { exports: {} };
  new Function("require", "module", "exports", "window", "document", output)(
    (name: string) => {
      assert.ok(name in mocks, `Unexpected dependency: ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
    window,
    document,
  );
  return {
    scheduler: module.exports as Scheduler,
    timers,
    calls,
    document,
    /** Runs the one timer still waiting, if there is exactly one such. */
    fire: () => {
      const [id] = [...live.keys()].slice(-1);
      const fn = live.get(id);
      live.delete(id);
      fn?.();
    },
    /** The delays of the timers still waiting. */
    pending: () => [...live.keys()].map((id) => timers[id - 1]),
    emit: (name: string) => listeners.get(name)?.(),
  };
}

const settle = () => new Promise((resolve) => setImmediate(resolve));

/** One push attempt; the delay of the retry it scheduled, or null when it scheduled none. */
async function attempt(s: { scheduler: Scheduler; timers: number[] }): Promise<number | null> {
  const before = s.timers.length;
  s.scheduler.flushSyncNow();
  await settle();
  return s.timers.length > before ? s.timers[s.timers.length - 1] : null;
}

const network: Outcome = { ok: false, reason: "network" };
const ok: Outcome = { ok: true, accepted: 1, rejected: 0 };

test("a push that cannot reach the server retries further apart each time, up to ten minutes", async () => {
  const s = load([network, network, network, network, network, network, network, ok, network]);
  s.scheduler.startProfileSync();
  const delays: Array<number | null> = [];
  for (let i = 0; i < 9; i += 1) delays.push(await attempt(s));
  const min = 60_000;
  assert.deepEqual(delays, [
    30_000,
    1 * min,
    2 * min,
    4 * min,
    8 * min,
    10 * min,
    10 * min,
    // A push that went through retries nothing and starts the steps over.
    null,
    30_000,
  ]);
  s.scheduler.stopProfileSync();
});

const PULL_INTERVAL = 15 * 60000;

test("the 15 minute pull does not run while the window is hidden, and the next time it shows pulls once", async () => {
  const s = load([], { lastPullAt: () => Date.now() - 20 * 60000 });
  s.scheduler.startProfileSync();
  s.fire();
  await settle();
  assert.equal(s.calls.pull, 1, "the first pull on start");
  assert.equal(s.timers.at(-1), PULL_INTERVAL);

  s.document.visibilityState = "hidden";
  s.fire();
  await settle();
  assert.equal(s.calls.pull, 1, "hidden: no pull");
  assert.deepEqual(s.pending(), [], "and no timer left running");

  s.document.visibilityState = "visible";
  s.emit("visibilitychange");
  s.fire();
  await settle();
  assert.equal(s.calls.pull, 2, "visible and stale: one pull");
  s.scheduler.stopProfileSync();
});

test("a pull skipped while hidden is made up on showing, even when the last one was recent", async () => {
  const s = load([], { lastPullAt: () => Date.now() - 60000 });
  s.scheduler.startProfileSync();
  s.fire();
  await settle();
  s.document.visibilityState = "hidden";
  s.fire();
  await settle();
  assert.equal(s.calls.pull, 1);
  s.document.visibilityState = "visible";
  s.emit("visibilitychange");
  s.fire();
  await settle();
  assert.equal(s.calls.pull, 2, "the skipped pull is not lost");
  // Showing again with nothing skipped and nothing stale pulls nothing.
  s.emit("visibilitychange");
  assert.equal(s.timers.length, 4);
  assert.deepEqual(s.pending(), [PULL_INTERVAL]);
  s.scheduler.stopProfileSync();
});

test("a local change while offline waits for the retry step instead of the debounce", async () => {
  const s = load([network, network, ok]);
  s.scheduler.startProfileSync();
  const mark = () => {
    const before = s.timers.length;
    s.scheduler.markSectionDirty("settings" as never);
    return s.timers[before];
  };
  assert.equal(await attempt(s), 30_000);
  const first = mark();
  assert.ok(first > 29_000 && first <= 30_000, `waits out the 30 s step, not ${first}`);
  assert.equal(await attempt(s), 60_000);
  const second = mark();
  assert.ok(second > 59_000 && second <= 60_000, `waits out the 60 s step, not ${second}`);
  assert.equal(await attempt(s), null);
  const after = mark();
  assert.ok(after <= 5_000, `a push that went through clears the wait, got ${after}`);
  s.scheduler.stopProfileSync();
});

test("a pull that got through lets a waiting push go at once", async () => {
  const s = load([network, ok], {
    pulls: [{ ok: true, accepted: 0, rejected: 0 }],
    queued: () => 1,
  });
  s.scheduler.startProfileSync();
  assert.equal(await attempt(s), 30_000, "the push cannot reach the server");
  s.scheduler.markSectionDirty("settings" as never);
  const waits = s.timers.at(-1)!;
  assert.ok(waits > 29_000, "and waits out its step");

  s.scheduler.requestSyncPull();
  s.fire();
  await settle();
  assert.equal(s.calls.pull, 1);
  const flush = s.pending().filter((delay) => delay <= 5_000);
  assert.equal(flush.length, 1, "the flush after the pull is not held back by the backoff");
  assert.ok(flush[0] <= 5_000);
  s.scheduler.stopProfileSync();
});
