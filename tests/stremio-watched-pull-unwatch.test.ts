// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import "./_localstorage-stub.ts";
import type { LibraryItem } from "../src/lib/stremio.ts";
import { cloudWatchedIsActiveProfile } from "../src/lib/active-profile-id.ts";
import {
  clearMovieWatched,
  isMovieWatchedLocal,
  resetMovieWatchedCache,
  setMovieWatchedLocal,
} from "../src/lib/movie-watched.ts";
import {
  reconcileRemoteWatched,
  resetReconciledStremioWatched,
} from "../src/lib/stremio-watched-pull.ts";
import { isWatchedFlagged, setWatchedFlag } from "../src/lib/watched-flag.ts";

const MARKED = Date.parse("2026-12-01T10:00:00Z");
const LATER = "2026-12-02T10:00:00.000Z";
const WITHIN_GRACE = new Date(MARKED + 60_000).toISOString();
const PAST_GRACE = new Date(MARKED + 10 * 60_000).toISOString();
const EARLIER = "2026-11-30T10:00:00.000Z";

function item(id: string, type: string, mtime: string, flagged = 0, times = 0): LibraryItem {
  return {
    _id: id,
    type,
    name: id,
    _mtime: mtime,
    state: { flaggedWatched: flagged, timesWatched: times },
  } as unknown as LibraryItem;
}

function markAt(id: string, at: number | null): void {
  const realNow = Date.now;
  Date.now = () => at ?? realNow();
  try {
    setMovieWatchedLocal(id, true);
  } finally {
    Date.now = realNow;
  }
}

function fresh(): void {
  clearMovieWatched();
  localStorage.clear();
  resetReconciledStremioWatched();
}

test("a film unwatched on another device after the local mark is unmarked here", () => {
  fresh();
  markAt("tt1", MARKED);
  reconcileRemoteWatched([item("tt1", "movie", LATER)]);
  assert.equal(isMovieWatchedLocal("tt1"), false);
});

test("un-setting a film also clears its watched flag, so no card still says Watched", () => {
  fresh();
  markAt("tt1", MARKED);
  setWatchedFlag("tt1", true);
  assert.equal(isWatchedFlagged("tt1"), true);
  reconcileRemoteWatched([item("tt1", "movie", LATER)]);
  assert.equal(isMovieWatchedLocal("tt1"), false);
  assert.equal(isWatchedFlagged("tt1"), false);
});

test("a kept mark keeps its watched flag too", () => {
  fresh();
  markAt("tt1", MARKED);
  setWatchedFlag("tt1", true);
  reconcileRemoteWatched([item("tt1", "movie", WITHIN_GRACE)]);
  assert.equal(isMovieWatchedLocal("tt1"), true);
  assert.equal(isWatchedFlagged("tt1"), true);
});

test("an unwatched record a minute after the mark is Harbor's own progress write and is kept", () => {
  fresh();
  markAt("tt1", MARKED);
  reconcileRemoteWatched([item("tt1", "movie", WITHIN_GRACE)]);
  assert.equal(isMovieWatchedLocal("tt1"), true);
});

test("an unwatched record ten minutes after the mark is an unwatch elsewhere", () => {
  fresh();
  markAt("tt1", MARKED);
  reconcileRemoteWatched([item("tt1", "movie", PAST_GRACE)]);
  assert.equal(isMovieWatchedLocal("tt1"), false);
});

test("a record with no state, or none of the watch counts, says nothing and keeps the mark", () => {
  fresh();
  markAt("tt1", MARKED);
  markAt("tt2", MARKED);
  const noState = { _id: "tt1", type: "movie", name: "a", _mtime: LATER } as unknown as LibraryItem;
  const emptyState = { ...noState, _id: "tt2", state: {} } as unknown as LibraryItem;
  reconcileRemoteWatched([noState, emptyState]);
  assert.equal(isMovieWatchedLocal("tt1"), true);
  assert.equal(isMovieWatchedLocal("tt2"), true);
});

test("a record whose _mtime cannot be read never un-sets a mark", () => {
  fresh();
  markAt("tt1", MARKED);
  reconcileRemoteWatched([item("tt1", "movie", "not a date")]);
  assert.equal(isMovieWatchedLocal("tt1"), true);
});

test("with a separate library, a non-primary profile ignores the cloud's unwatch", () => {
  fresh();
  localStorage.setItem(
    "harbor.profiles.v1",
    JSON.stringify({
      activeId: "p2",
      profiles: [
        { id: "p1", isPrimary: true },
        { id: "p2", shareStremioWith: "p1" },
      ],
    }),
  );
  markAt("tt1", MARKED);
  assert.equal(cloudWatchedIsActiveProfile(), false);
  reconcileRemoteWatched([item("tt1", "movie", LATER)]);
  assert.equal(isMovieWatchedLocal("tt1"), true);
  localStorage.removeItem("harbor.profiles.v1");
});

test("an unwatched record older than the local mark leaves the mark alone", () => {
  fresh();
  markAt("tt1", MARKED);
  reconcileRemoteWatched([item("tt1", "movie", EARLIER)]);
  assert.equal(isMovieWatchedLocal("tt1"), true);
});

test("a mark made before times were recorded is never unset", () => {
  fresh();
  localStorage.setItem("harbor.moviewatched.v1", JSON.stringify(["tt1"]));
  resetMovieWatchedCache();
  assert.equal(isMovieWatchedLocal("tt1"), true);
  reconcileRemoteWatched([item("tt1", "movie", LATER)]);
  assert.equal(isMovieWatchedLocal("tt1"), true);
});

test("a series is untouched, and so is a film the cloud still counts as watched", () => {
  fresh();
  markAt("tt2", MARKED);
  markAt("tt3", MARKED);
  reconcileRemoteWatched([item("tt2", "series", LATER), item("tt3", "movie", LATER, 0, 1)]);
  assert.equal(isMovieWatchedLocal("tt2"), true);
  assert.equal(isMovieWatchedLocal("tt3"), true);
});

test("unmarking a film locally drops its mark time, so a later mark without one is kept", () => {
  fresh();
  markAt("tt1", MARKED);
  setMovieWatchedLocal("tt1", false);
  localStorage.setItem("harbor.moviewatched.v1", JSON.stringify(["tt1"]));
  resetMovieWatchedCache();
  reconcileRemoteWatched([item("tt1", "movie", LATER)]);
  assert.equal(isMovieWatchedLocal("tt1"), true);
});

test("mark times are kept per profile, next to that profile's watched set", () => {
  fresh();
  const profiles = (activeId: string) =>
    localStorage.setItem(
      "harbor.profiles.v1",
      JSON.stringify({
        activeId,
        profiles: [{ id: "p1", isPrimary: true }, { id: "p2" }],
      }),
    );
  profiles("p1");
  markAt("tt1", MARKED);
  profiles("p2");
  markAt("tt9", MARKED + 5);
  const read = (key: string) => JSON.parse(localStorage.getItem(key) ?? "null");
  assert.deepEqual(read("harbor.moviewatched.at.v1.p1"), { tt1: MARKED });
  assert.deepEqual(read("harbor.moviewatched.at.v1.p2"), { tt9: MARKED + 5 });
  assert.equal(localStorage.getItem("harbor.moviewatched.at.v1"), null);
  profiles("p1");
  setMovieWatchedLocal("tt1", false);
  assert.deepEqual(read("harbor.moviewatched.at.v1.p1") ?? {}, {});
  assert.deepEqual(read("harbor.moviewatched.at.v1.p2"), { tt9: MARKED + 5 });
  localStorage.removeItem("harbor.profiles.v1");
});
