// @ts-expect-error Node test types are outside browser config.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside browser config.
import test from "node:test";
import { movieDoneWith } from "../src/lib/stremio";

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
