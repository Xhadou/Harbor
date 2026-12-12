// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import uiFallback from "../src/lib/i18n/locales/ui-fallback.ts";
import type { SyncStatus } from "../src/lib/profile-sync/types.ts";
import { readTvSync } from "../src/views/settings/tv-panel/sync-read.ts";

const LINE =
  "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.";

const NOW = 1_000_000;
const settled: SyncStatus = {
  phase: "idle",
  armed: true,
  rosterWired: true,
  everPulled: true,
  queued: 0,
  queuedSince: null,
  lastPullAt: 0,
  lastPushAt: 0,
  lastError: null,
  notSyncing: 0,
};
const read = (patch: Partial<SyncStatus>, scoped = true) =>
  readTvSync({ ...settled, ...patch }, { ready: true, scoped, now: NOW });

test("the Settings sync status says when something is too large to sync", () => {
  const line = read({ notSyncing: 1 });
  assert.equal(line.line, LINE);
  assert.equal(line.tone, "warn");
  assert.equal(read({ notSyncing: 3 }).line, LINE, "however many documents are over");
  assert.notEqual(read({ notSyncing: 0 }).line, LINE);
});

test("a failed sync is the more urgent message, and being signed out outranks both", () => {
  assert.match(read({ notSyncing: 1, lastError: "network" }).line, /couldn't finish/);
  assert.match(read({ notSyncing: 1, phase: "signed-out" }).line, /Sign in to Harbor/);
  assert.match(read({ notSyncing: 1 }, false).line, /Choose a profile/);
});

test("the too-large line stays until the document fits, ahead of queued and sent", () => {
  assert.equal(read({ notSyncing: 1, queued: 2, lastPushAt: NOW - 5000 }).line, LINE);
  assert.equal(read({ queued: 2 }).line, "2 changes waiting to sync.");
  assert.equal(read({ queued: 1 }).line, "1 change waiting to sync.");
  assert.equal(read({ lastPushAt: NOW - 5000 }).line, "Sent to your account just now.");
  assert.equal(read({ lastPushAt: NOW - 120_000 }).line, "Sent to your account 2m ago.");
});

test("the line has a translation entry, so a locale without one still shows it", () => {
  assert.equal(uiFallback[LINE], LINE);
});
