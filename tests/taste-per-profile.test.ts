import assert from "node:assert/strict";
import test from "node:test";

/**
 * Discover's taste and the feed's thumbs used to be one device-wide store that every profile
 * trained. Each profile now has its own; what was learned before goes to the primary.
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

const profiles = [{ id: "kid" }, { id: "main", isPrimary: true }, { id: "guest" }];
function select(id: string) {
  store.set("harbor.profiles.v1", JSON.stringify({ profiles, activeId: id }));
  for (const fn of listeners.get("harbor:active-profile-changed") ?? []) fn();
}

// The device as it was: one taste and one set of votes, and a non-primary profile active.
store.set("harbor.profiles.v1", JSON.stringify({ profiles, activeId: "kid" }));
store.set(
  "harbor.discover.v1",
  JSON.stringify({ events: [{ id: "tt0000001", kind: "play", ts: 1 }] }),
);
store.set("harbor.feed-prefs.v1", JSON.stringify({ votes: { tt0000002: "up" }, updatedAt: 5 }));

const discover = await import("@/lib/discover/store");
const prefs = await import("@/lib/feed/preferences");

test("what the device learned moves to the primary and the old keys go", () => {
  assert.equal(discover.getStore().events.length, 0);
  assert.equal(prefs.getVote("tt0000002"), null);

  assert.equal(store.has("harbor.discover.v1"), false);
  assert.equal(store.has("harbor.feed-prefs.v1"), false);
  assert.equal(store.has("harbor.feed-prefs.v2"), false);
  assert.equal(
    JSON.parse(store.get("harbor.discover.v1.main")!).events[0].id,
    "tt0000001",
    "the primary owns the device's events",
  );
  assert.equal(store.has("harbor.discover.v1.kid"), false);

  select("main");
  assert.deepEqual(
    discover.getStore().events.map((e) => e.id),
    ["tt0000001"],
  );
  assert.equal(prefs.getVote("tt0000002"), "up");
  assert.ok(store.has("harbor.feed-prefs.v2.main"));
});

test("profiles do not see each other's votes or events, and a switch notifies", () => {
  select("guest");
  let tasteChanges = 0;
  let voteChanges = 0;
  const offTaste = discover.subscribe(() => tasteChanges++);
  const offVotes = prefs.subscribePrefs(() => voteChanges++);

  prefs.setVote("tt0000003", "down");
  discover.trackEvent("tt0000003", "detail");
  assert.deepEqual([...prefs.getDownvotedIds()], ["tt0000003"]);
  assert.equal(prefs.getVote("tt0000002"), null);

  tasteChanges = 0;
  voteChanges = 0;
  // The guest's event is still waiting on its debounced write; it must land on the guest.
  select("main");
  assert.equal(tasteChanges, 1);
  assert.equal(voteChanges, 1);
  assert.equal(prefs.getVote("tt0000003"), null);
  assert.equal(prefs.getVote("tt0000002"), "up");
  assert.deepEqual(
    discover.getStore().events.map((e) => e.id),
    ["tt0000001"],
  );
  assert.deepEqual(
    JSON.parse(store.get("harbor.discover.v1.guest")!).events.map((e: { id: string }) => e.id),
    ["tt0000003"],
  );

  select("guest");
  assert.equal(prefs.getVote("tt0000003"), "down");
  assert.deepEqual(
    discover.getStore().events.map((e) => e.id),
    ["tt0000003"],
  );

  select("kid");
  assert.equal(discover.getStore().events.length, 0);
  assert.equal(prefs.getVoteEntries().length, 0);

  offTaste();
  offVotes();
});

test("a device-wide value restored later still goes to the primary, never over its own", () => {
  store.set("harbor.feed-prefs.v2", JSON.stringify({ votes: {}, updatedAt: 9 }));
  select("guest");
  select("kid");
  prefs.getVote("anything");
  assert.equal(store.has("harbor.feed-prefs.v2"), false);
  select("main");
  assert.equal(prefs.getVote("tt0000002"), "up");
});
