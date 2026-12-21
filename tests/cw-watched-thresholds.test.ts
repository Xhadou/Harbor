// @ts-expect-error Node test types are outside browser config.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside browser config.
import test from "node:test";
import {
  cwItemFinishedRatio,
  isCwMember,
  localCwFlaggedWatched,
  movieDoneWith,
  type LibraryItem,
} from "../src/lib/stremio";
import { setCurrentWatchedThresholds } from "../src/lib/watched-threshold";

const FILM = { id: "tt1" };
const at = (ratio: number, flagged = 0) => ({ timeOffset: ratio * 1000, flaggedWatched: flagged });

test("a film closed in its credits is done with", () => {
  assert.equal(movieDoneWith(at(0.92), 1000, FILM), true);
  assert.equal(movieDoneWith(at(0.95, 1), 1000, FILM), true);
});

test("a film paused near its end stays to be finished, watched or not", () => {
  assert.equal(movieDoneWith(at(0.75), 1000, FILM), false);
  assert.equal(movieDoneWith(at(0.85, 1), 1000, FILM), false);
});

test("a film marked watched by hand before 70% is done with", () => {
  assert.equal(movieDoneWith(at(0.2, 1), 1000, FILM), true);
  assert.equal(movieDoneWith(at(0, 1), 1000, FILM), true);
});

test("a film in progress and not flagged stays", () => {
  assert.equal(movieDoneWith(at(0.4), 1000, FILM), false);
  assert.equal(movieDoneWith(at(0.4), 0, FILM), false);
});

const local = (type: "movie" | "series", ratio: number) => ({
  id: "tt1",
  type,
  positionMs: ratio * 1000,
  durationMs: 1000,
});

test("a saved film marked watched elsewhere under 70% is flagged, so Home drops its card", () => {
  const flagged = localCwFlaggedWatched(local("movie", 0.51), true);
  assert.equal(flagged, 1);
  assert.equal(movieDoneWith({ timeOffset: 510, flaggedWatched: flagged }, 1000, FILM), true);
});

test("a saved film marked watched but paused at 70-90% stays to be finished", () => {
  const flagged = localCwFlaggedWatched(local("movie", 0.77), true);
  assert.equal(movieDoneWith({ timeOffset: 770, flaggedWatched: flagged }, 1000, FILM), false);
});

test("a saved film past 90% is flagged whether or not it was marked", () => {
  assert.equal(localCwFlaggedWatched(local("movie", 0.93), false), 1);
});

test("a saved film that was not marked watched stays unflagged", () => {
  assert.equal(localCwFlaggedWatched(local("movie", 0.51), false), 0);
});

test("a marked watched flag does not apply to a series entry", () => {
  assert.equal(localCwFlaggedWatched(local("series", 0.51), true), 0);
});

function withPicked(movies: number | null, anime: number | null, run: () => void) {
  setCurrentWatchedThresholds({ nonAnimeWatchedThreshold: movies, animeWatchedThreshold: anime });
  try {
    run();
  } finally {
    setCurrentWatchedThresholds({ nonAnimeWatchedThreshold: null, animeWatchedThreshold: null });
  }
}

const card = (id: string, ratio: number, flagged = 0): LibraryItem => ({
  _id: id,
  type: "movie",
  name: id,
  removed: false,
  temp: false,
  _ctime: "",
  _mtime: "",
  state: { timeOffset: ratio * 1000, duration: 1000, flaggedWatched: flagged },
});

test("a picked percentage decides when a film leaves Continue Watching", () => {
  withPicked(60, null, () => {
    assert.equal(isCwMember(card("tt1", 0.59)), true);
    assert.equal(isCwMember(card("tt1", 0.6)), false);
    assert.equal(localCwFlaggedWatched(local("movie", 0.6), false), 1);
  });
  withPicked(95, null, () => {
    assert.equal(isCwMember(card("tt1", 0.92)), true);
    assert.equal(isCwMember(card("tt1", 0.95)), false);
  });
});

test("a film another app flagged past 70% still waits for a higher picked percentage", () => {
  withPicked(95, null, () => assert.equal(isCwMember(card("tt1", 0.75, 1)), true));
});

test("the anime percentage applies to anime ids and the other one does not", () => {
  withPicked(95, 60, () => {
    assert.equal(cwItemFinishedRatio(card("kitsu:7", 0)), 0.6);
    assert.equal(cwItemFinishedRatio({ ...card("tt1", 0), isAnime: true }), 0.6);
    assert.equal(cwItemFinishedRatio(card("tt1", 0)), 0.95);
  });
});

test("nothing picked keeps the 90% rule", () => {
  assert.equal(cwItemFinishedRatio(card("tt1", 0)), 0.9);
  assert.equal(cwItemFinishedRatio(card("kitsu:7", 0)), 0.9);
});
