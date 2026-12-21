import assert from "node:assert/strict";
import test from "node:test";
import "./_localstorage-stub.ts";
import { DEFAULT } from "../src/lib/settings/defaults.ts";
import {
  configuredWatchedThreshold,
  reachedWatched,
  setCurrentWatchedThresholds,
  watchedThreshold,
} from "../src/lib/watched-threshold.ts";
import { mergeHistory } from "../src/views/library/history-merge.ts";

test("a profile without a chosen threshold keeps every caller's own cut-off", () => {
  assert.equal(DEFAULT.animeWatchedThreshold, null);
  assert.equal(DEFAULT.nonAnimeWatchedThreshold, null);
  assert.equal(configuredWatchedThreshold(DEFAULT, true), null);
  assert.equal(watchedThreshold(DEFAULT, false, 70), 70);
  assert.equal(watchedThreshold(DEFAULT, true, 90), 90);
});

test("a chosen threshold applies to its kind of title and stays within 50-100", () => {
  const settings = { animeWatchedThreshold: 75, nonAnimeWatchedThreshold: 120 };
  assert.equal(watchedThreshold(settings, true, 90), 75);
  assert.equal(watchedThreshold(settings, false, 90), 99);
  assert.equal(watchedThreshold({ ...settings, animeWatchedThreshold: 10 }, true, 90), 50);
});

test("the watch history and the shared check follow the pick as soon as it changes", () => {
  const item = (timeOffset: number) =>
    ({
      _id: "tt0111161",
      type: "movie",
      name: "Film",
      removed: false,
      temp: false,
      _ctime: "2026-01-01T00:00:00Z",
      _mtime: "2026-01-02T00:00:00Z",
      state: { timeOffset, duration: 100, flaggedWatched: 0, timesWatched: 0 },
    }) as never;
  const watched = (pos: number) => mergeHistory([item(pos)], [])[0].watched;
  try {
    assert.equal(watched(85), false);
    assert.equal(watched(90), true);
    setCurrentWatchedThresholds({ animeWatchedThreshold: null, nonAnimeWatchedThreshold: 80 });
    assert.equal(watched(85), true);
    assert.equal(reachedWatched("tt0111161", 79, 100, 90), false);
    assert.equal(reachedWatched("kitsu:1", 85, 100, 90), false, "anime keeps its own cut-off");
    assert.equal(reachedWatched("tt0111161", 5, 0, 90), false, "no length, no answer");
  } finally {
    setCurrentWatchedThresholds({ animeWatchedThreshold: null, nonAnimeWatchedThreshold: null });
  }
});
