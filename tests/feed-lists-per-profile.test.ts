import assert from "node:assert/strict";
import test from "node:test";

/**
 * The feed's saved, skipped and blocked titles used to be one list per device. Each profile
 * now has its own; what the device had goes to the primary.
 */
const store = new Map<string, string>();
const listeners = new Map<string, Set<() => void>>();
const g = globalThis as Record<string, unknown>;
g.localStorage = {
  getItem: (k: string) => store.get(k) ?? null,
  setItem: (k: string, v: string) => void store.set(k, String(v)),
  removeItem: (k: string) => void store.delete(k),
  clear: () => store.clear(),
  key: (i: number) => [...store.keys()][i] ?? null,
  get length() {
    return store.size;
  },
};
g.window = globalThis;
g.addEventListener = (name: string, fn: () => void) => {
  if (!listeners.has(name)) listeners.set(name, new Set());
  listeners.get(name)!.add(fn);
};
g.removeEventListener = (name: string, fn: () => void) => listeners.get(name)?.delete(fn);

const profiles = [{ id: "kid" }, { id: "main", isPrimary: true }];
function select(id: string) {
  store.set("harbor.profiles.v1", JSON.stringify({ profiles, activeId: id }));
  for (const fn of listeners.get("harbor:active-profile-changed") ?? []) fn();
}

store.set("harbor.profiles.v1", JSON.stringify({ profiles, activeId: "kid" }));
store.set("harbor.feed.saved", JSON.stringify([{ id: "tt1", savedAt: 1 }]));
store.set("harbor.feed.blocked", JSON.stringify(["tt2"]));
store.set("harbor.feed.skipped", JSON.stringify({ tt3: Date.now() + 60_000 }));

const saved = await import("@/lib/feed/saved");
const skipped = await import("@/lib/feed/skipped");

test("the device's lists move to the primary", () => {
  assert.equal(saved.isSaved("tt1"), false);
  assert.equal(skipped.isQueueItemHidden("tt2"), false);
  assert.equal(skipped.isQueueItemHidden("tt3"), false);
  for (const k of ["harbor.feed.saved", "harbor.feed.blocked", "harbor.feed.skipped"]) {
    assert.equal(store.has(k), false, `${k} is gone`);
  }
  select("main");
  assert.equal(saved.isSaved("tt1"), true);
  assert.equal(skipped.isQueueItemHidden("tt2"), true);
  assert.equal(skipped.isQueueItemHidden("tt3"), true);
});

test("what one profile saves, skips or blocks stays with it", () => {
  select("kid");
  saved.toggleSaved("tt9");
  skipped.blockQueueItem("tt8");
  skipped.snoozeQueueItem("tt7");
  assert.equal(saved.isSaved("tt9"), true);
  assert.equal(skipped.isQueueItemHidden("tt8"), true);
  select("main");
  assert.equal(saved.isSaved("tt9"), false);
  assert.equal(skipped.isQueueItemHidden("tt8"), false);
  assert.equal(skipped.isQueueItemHidden("tt7"), false);
});
