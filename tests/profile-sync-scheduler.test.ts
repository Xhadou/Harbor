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
function load(outcomes: Outcome[]) {
  const timers: number[] = [];
  const window = {
    setTimeout: (_fn: () => void, delay: number) => timers.push(delay),
    clearTimeout: () => {},
    addEventListener: () => {},
    removeEventListener: () => {},
  };
  const mocks: Record<string, unknown> = {
    "@/lib/active-profile-id": { activeProfileId: () => "p1" },
    "@/lib/theme-auth": { subscribeAuthor: () => () => {} },
    "./engine": {
      rateLimitRemaining: () => 0,
      runPull: async () => ({ ok: false, reason: "auth" }),
      runPush: async () => outcomes.shift() ?? { ok: true, accepted: 0, rejected: 0 },
    },
    "./id-map": { syncIdFor: (id: string) => `s-${id}` },
    "./parked": { clearParked: () => {}, readParked: () => null },
    "./queue": {
      enqueueClear: () => {},
      enqueueDirty: () => {},
      queueSize: () => 0,
      queuedSince: () => null,
    },
    "./revs": { lastPullAt: () => 0 },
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
    { visibilityState: "visible" },
  );
  return { scheduler: module.exports as Scheduler, timers };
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
