import { activeProfileId } from "@/lib/active-profile-id";
import { subscribeAuthor } from "@/lib/theme-auth";
import { rateLimitRemaining, runPull, runPush } from "./engine";
import { syncIdFor } from "./id-map";
import { clearParked, readParked } from "./parked";
import { enqueueClear, enqueueDirty, queueSize, queuedSince } from "./queue";
import { lastPullAt } from "./revs";
import { registerRosterSection } from "./roster-section";
import { docKey, isAccountSection, sectionAdapter } from "./sections";
import { patchSyncStatus } from "./status";
import { ACCOUNT_SCOPE, type SectionKey } from "./types";

/**
 * 2500ms is chosen against three real numbers rather than taste: a row drag emits one
 * mutation per step, nginx sits at 6r/m on some routes, and the existing ratings push
 * already self throttles at 1100ms.
 */
const DEBOUNCE_MS = 2500;
const PUSH_FLOOR_MS = 5000;
const PULL_INTERVAL_MS = 15 * 60000;
const FOREGROUND_STALE_MS = 5 * 60000;
const PULL_BACKOFF_MS = [8000, 30000, 120000, 600000];
/** A push that could not reach the server: 30 s, doubling to a 10 minute ceiling. */
const PUSH_RETRY_MS = 30000;
const PUSH_RETRY_MAX_MS = 10 * 60000;

let started = false;
let busy = false;
/** The pull or push that is under way, and the last one before that. */
let underWay: Promise<unknown> = Promise.resolve();
let flushTimer = 0;
let pullTimer = 0;
let lastPushAt = 0;
let pullFailures = 0;
let pushFailures = 0;
/** Pushes in a row that left no less waiting than there was. */
let pushesStuck = 0;
/** The earliest the next push may start after one could not reach the server. */
let retryAt = 0;
/** A timed pull came due while the window was hidden; it is made up on showing. */
let pullSkipped = false;
const cleanups: Array<() => void> = [];

function refreshQueueStatus(): void {
  patchSyncStatus({ queued: queueSize(), queuedSince: queuedSince() });
}

/** The server was reached, so the wait a failed push asked for no longer applies. */
function clearPushBackoff(): void {
  pushFailures = 0;
  retryAt = 0;
}

export function scheduleFlush(delay = DEBOUNCE_MS): void {
  if (!started) return;
  const now = Date.now();
  const floor = Math.max(0, lastPushAt + PUSH_FLOOR_MS - now);
  const wait = Math.max(delay, floor, rateLimitRemaining(now), retryAt - now);
  window.clearTimeout(flushTimer);
  flushTimer = window.setTimeout(() => void flush(), wait);
}

/**
 * One push holds only so much, and a refused change is to be sent again. The next follows soon as
 * long as fewer are waiting each time; otherwise further apart, as when the server can't be reached.
 */
function sendTheRest(before: number): void {
  const left = queueSize();
  pushesStuck = left < before ? 0 : pushesStuck + 1;
  if (left === 0) return;
  const wait = PUSH_RETRY_MS * 2 ** Math.min(pushesStuck - 2, 8);
  scheduleFlush(pushesStuck < 2 ? PUSH_FLOOR_MS : Math.min(wait, PUSH_RETRY_MAX_MS));
}

async function flush(): Promise<void> {
  if (busy) {
    scheduleFlush(1000);
    return;
  }
  underWay = push();
  await underWay;
}

async function push(): Promise<void> {
  busy = true;
  const waiting = queueSize();
  try {
    const outcome = await runPush();
    if (outcome.ok) {
      lastPushAt = Date.now();
      clearPushBackoff();
      if (outcome.accepted + outcome.rejected > 0) sendTheRest(waiting);
    } else if (outcome.reason === "network") {
      const retry = Math.min(PUSH_RETRY_MS * 2 ** pushFailures, PUSH_RETRY_MAX_MS);
      retryAt = Date.now() + retry;
      scheduleFlush(retry);
      pushFailures = Math.min(pushFailures + 1, 8);
    }
  } finally {
    busy = false;
    refreshQueueStatus();
  }
}

/**
 * A flush on pagehide cannot be awaited, so the request may die with the process. That is
 * why the queue is persisted: the write is not lost, it goes up on next launch.
 *
 * A rate limit or the wait after a push that could not reach the server holds this back too:
 * hiding the window is no reason to ask a server again that has just refused. The flush that
 * is already waiting for that time stays where it is.
 */
export function flushSyncNow(): void {
  if (mayPush()) void flush();
}

function mayPush(): boolean {
  const now = Date.now();
  if (rateLimitRemaining(now) > 0 || retryAt > now) return false;
  window.clearTimeout(flushTimer);
  return true;
}

/**
 * For an app that is about to end and can wait a moment: what is under way finishes, and what
 * is queued after it goes too. Never fails; what could not go is sent on the next launch.
 */
export async function sendQueued(): Promise<void> {
  await underWay.catch(() => {});
  if (started && mayPush()) await flush().catch(() => {});
}

function schedulePull(delay: number): void {
  if (!started) return;
  window.clearTimeout(pullTimer);
  pullTimer = window.setTimeout(() => {
    // A pull someone asked for now (delay 0) always runs; the timed ones wait for the window.
    if (delay > 0 && document.visibilityState === "hidden") {
      pullSkipped = true;
      return;
    }
    void pull();
  }, delay);
}

async function pull(): Promise<void> {
  if (busy) {
    schedulePull(2000);
    return;
  }
  underWay = pullNow();
  await underWay;
}

async function pullNow(): Promise<void> {
  busy = true;
  // Owed until a pull actually runs: a pull that had to wait, or was skipped, still is.
  pullSkipped = false;
  let ok = false;
  let reason: string | null = null;
  try {
    const outcome = await runPull();
    ok = outcome.ok;
    if (!outcome.ok) reason = outcome.reason ?? "network";
  } finally {
    busy = false;
  }
  if (ok) {
    pullFailures = 0;
    clearPushBackoff();
    // A6 reconnect order: pull first, then push only what still differs.
    if (queueSize() > 0) scheduleFlush(0);
    schedulePull(PULL_INTERVAL_MS);
    return;
  }
  if (reason === "auth") {
    schedulePull(PULL_INTERVAL_MS);
    return;
  }
  const step = Math.min(pullFailures, PULL_BACKOFF_MS.length - 1);
  pullFailures += 1;
  schedulePull(PULL_BACKOFF_MS[step]);
}

export function requestSyncPull(): void {
  schedulePull(0);
}

function scopeFor(section: SectionKey, profileId?: string): string | null {
  if (isAccountSection(section)) return ACCOUNT_SCOPE;
  const local = profileId || activeProfileId();
  if (!local || local === "default") return null;
  return syncIdFor(local);
}

/**
 * A profile with no syncId yet has nothing to push to, and silently dropping the mark is
 * correct: the roster push issues the syncId, and the section goes up on the next
 * mutation after that.
 */
export function markSectionDirty(section: SectionKey, profileId?: string): void {
  const scope = scopeFor(section, profileId);
  if (!scope) return;
  enqueueDirty(docKey(section, scope));
  refreshQueueStatus();
  scheduleFlush();
}

export function markSectionCleared(section: SectionKey, profileId?: string): void {
  const scope = scopeFor(section, profileId);
  if (!scope) return;
  enqueueClear(docKey(section, scope));
  refreshQueueStatus();
  scheduleFlush();
}

/**
 * A3 step 3. The parked value is written back locally so the screen changes at once, then
 * queued at the fresh baseRev the rejection taught us, so this time it wins cleanly.
 */
export function restoreParkedSection(section: SectionKey, profileId?: string): boolean {
  const scope = scopeFor(section, profileId);
  if (!scope) return false;
  const key = docKey(section, scope);
  const parked = readParked(key);
  const adapter = sectionAdapter(section);
  if (!parked || !adapter) return false;
  try {
    adapter.write(profileId || activeProfileId(), parked.value);
  } catch {
    return false;
  }
  clearParked(key);
  clearPushBackoff();
  enqueueDirty(key);
  refreshQueueStatus();
  scheduleFlush(0);
  return true;
}

export function startProfileSync(): () => void {
  if (started) return stopProfileSync;
  started = true;
  registerRosterSection();
  refreshQueueStatus();

  const onVisibility = () => {
    if (document.visibilityState === "hidden") {
      flushSyncNow();
      return;
    }
    if (pullSkipped || Date.now() - lastPullAt() > FOREGROUND_STALE_MS) schedulePull(0);
  };
  const onHide = () => flushSyncNow();
  const onProfileChanged = () => schedulePull(0);
  const onProfilesEdited = () => markSectionDirty("profiles");
  const offAuthor = subscribeAuthor(() => schedulePull(0));

  window.addEventListener("visibilitychange", onVisibility);
  window.addEventListener("pagehide", onHide);
  window.addEventListener("harbor:active-profile-changed", onProfileChanged);
  window.addEventListener("harbor:profiles-updated", onProfilesEdited);
  cleanups.push(
    () => window.removeEventListener("visibilitychange", onVisibility),
    () => window.removeEventListener("pagehide", onHide),
    () => window.removeEventListener("harbor:active-profile-changed", onProfileChanged),
    () => window.removeEventListener("harbor:profiles-updated", onProfilesEdited),
    offAuthor,
  );

  schedulePull(0);
  return stopProfileSync;
}

export function stopProfileSync(): void {
  if (!started) return;
  started = false;
  retryAt = 0;
  pullSkipped = false;
  window.clearTimeout(flushTimer);
  window.clearTimeout(pullTimer);
  for (const fn of cleanups.splice(0)) fn();
}
