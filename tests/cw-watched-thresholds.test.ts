// @ts-expect-error Node test types are outside browser config.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside browser config.
import test from "node:test";
import { localCwFlaggedWatched, movieDoneWith } from "../src/lib/stremio";

const at = (ratio: number, flagged = 0) => ({ timeOffset: ratio * 1000, flaggedWatched: flagged });

test("a film closed in its credits is done with", () => {
  assert.equal(movieDoneWith(at(0.92), 1000), true);
  assert.equal(movieDoneWith(at(0.95, 1), 1000), true);
});

test("a film paused near its end stays to be finished, watched or not", () => {
  assert.equal(movieDoneWith(at(0.75), 1000), false);
  assert.equal(movieDoneWith(at(0.85, 1), 1000), false);
});

test("a film marked watched by hand before 70% is done with", () => {
  assert.equal(movieDoneWith(at(0.2, 1), 1000), true);
  assert.equal(movieDoneWith(at(0, 1), 1000), true);
});

test("a film in progress and not flagged stays", () => {
  assert.equal(movieDoneWith(at(0.4), 1000), false);
  assert.equal(movieDoneWith(at(0.4), 0), false);
});

const local = (type: "movie" | "series", ratio: number) => ({
  type,
  positionMs: ratio * 1000,
  durationMs: 1000,
});

test("a saved film marked watched elsewhere under 70% is flagged, so Home drops its card", () => {
  const flagged = localCwFlaggedWatched(local("movie", 0.51), true);
  assert.equal(flagged, 1);
  assert.equal(movieDoneWith({ timeOffset: 510, flaggedWatched: flagged }, 1000), true);
});

test("a saved film marked watched but paused at 70-90% stays to be finished", () => {
  const flagged = localCwFlaggedWatched(local("movie", 0.77), true);
  assert.equal(movieDoneWith({ timeOffset: 770, flaggedWatched: flagged }, 1000), false);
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
