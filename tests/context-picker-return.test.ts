// @ts-expect-error Node test types are outside browser config.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside browser config.
import test from "node:test";
import {
  pickerExitStack,
  pickerInPlaceOfPlayer,
  samePickerRequest,
} from "../src/lib/picker-return.ts";
import type { Frame } from "../src/lib/view.tsx";

const meta = { id: "tt-controlled", type: "series" as const, name: "Controlled series" };
const ep = { season: 2, episode: 3, videoId: "controlled:2:3" };
const home: Frame = { kind: "home" };
const detail: Frame = { kind: "meta", meta };

test("queue picker requests are distinct from manual requests for the same episode", () => {
  const picker: Frame = { kind: "picker", meta, episode: ep, queueItemId: "entry" };
  assert.equal(samePickerRequest(picker, meta, ep), false);
  assert.equal(samePickerRequest(picker, meta, ep, { queueItemId: "entry" }), true);
  assert.equal(samePickerRequest(picker, meta, ep, { queueItemId: "other" }), false);
});

test("a manual picker request supersedes automatic or remembered playback", () => {
  for (const previous of [{ autoPlay: true }, { resume: true }]) {
    const picker: Frame = { kind: "picker", meta, episode: ep, ...previous };
    assert.equal(samePickerRequest(picker, meta, ep, { autoPlay: false, resume: false }), false);
  }
});

test("ordinary picker cancellation retains the existing Details destination", () => {
  const picker: Frame = { kind: "picker", meta, episode: ep, intent: "download" };
  assert.deepEqual(pickerExitStack([home, picker], meta), [home, detail]);
  assert.deepEqual(pickerExitStack([home, detail, picker], meta), [home, detail]);
});

test("only a matching contextual download request returns to its original page", () => {
  const picker: Frame = {
    kind: "picker",
    meta,
    episode: ep,
    intent: "download",
    returnTo: "previous",
    contextRequestId: "panel-1",
  };
  assert.deepEqual(pickerExitStack([home, picker], meta), [home]);
  assert.deepEqual(pickerExitStack([home, detail, picker], meta), [home, detail]);
  assert.deepEqual(pickerExitStack([home, { ...picker, contextRequestId: undefined }], meta), [
    home,
    detail,
  ]);
  assert.deepEqual(pickerExitStack([home, { ...picker, intent: "play" }], meta), [home, detail]);
  const other = { ...meta, id: "other-series" };
  assert.deepEqual(pickerExitStack([home, picker], other), [home, { kind: "meta", meta: other }]);
});

test("picker identity distinguishes episodes, physical video IDs and contextual requests", () => {
  const picker: Frame = {
    kind: "picker",
    meta,
    episode: ep,
    intent: "download",
    contextRequestId: "panel-1",
  };
  const options = { intent: "download" as const, contextRequestId: "panel-1" };
  assert.equal(samePickerRequest(picker, meta, ep, options), true);
  assert.equal(samePickerRequest(picker, meta, { ...ep, episode: 4 }, options), false);
  assert.equal(samePickerRequest(picker, meta, { ...ep, videoId: "other-file" }, options), false);
  assert.equal(
    samePickerRequest(picker, meta, ep, { ...options, contextRequestId: "panel-2" }),
    false,
  );
  assert.equal(samePickerRequest(picker, { ...meta, type: "movie" }, undefined, options), false);
});

test("leaving a connecting player for its source list replaces the player, so Back cannot reopen it", () => {
  const src = { url: "https://example.test/stream", meta, episode: ep } as never;
  const auto: Frame = { kind: "picker", meta, episode: ep, autoPlay: true };
  const player: Frame = { kind: "player", src };
  // The list the player was started from goes with it; the new one takes its place.
  assert.deepEqual(pickerInPlaceOfPlayer([home, detail, auto, player], meta, ep), [home, detail]);
  // Opened from somewhere without a list under it (Continue Watching): only the player goes.
  assert.deepEqual(pickerInPlaceOfPlayer([home, player], meta, ep), [home]);
  // A list for another episode stays.
  const other: Frame = { kind: "picker", meta, episode: { ...ep, episode: 4 } };
  assert.deepEqual(pickerInPlaceOfPlayer([home, other, player], meta, ep), [home, other]);
});
