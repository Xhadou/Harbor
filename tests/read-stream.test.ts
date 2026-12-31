import assert from "node:assert/strict";
import test from "node:test";
import { parseStream } from "../src/lib/streams/parser";
import { mergedFrom, readStream } from "../src/lib/streams/read-stream";
import type { Stream } from "../src/lib/streams/types";

const given = (): Stream =>
  ({
    addonId: "a",
    addonName: "Addon",
    infoHash: "AB",
    name: "Addon 2160p",
    title: "A.Film.2024.2160p.WEB-DL.DV.DDP5.1.Atmos.H.265-GRP.mkv\n\u{1F464} 12 \u{1F4BE} 20 GB",
    sources: ["tracker:one"],
  }) as Stream;

test("a source read again is the same as one read anew", () => {
  const s = given(),
    merged = mergedFrom(s, [{ id: "a", name: "Addon" }]);
  for (let i = 0; i < 2; i++) assert.deepEqual(readStream(merged), parseStream(merged));
  // The same source from a second addon adds its trackers to the merged copy.
  merged.sources = ["tracker:one", "tracker:two"];
  assert.deepEqual(readStream(merged), parseStream(merged));
  assert.deepEqual(readStream(s), parseStream(s));
});

test("what is written onto one copy is not in the next", () => {
  const merged = mergedFrom(given(), [{ id: "a", name: "Addon" }]),
    first = readStream(merged);
  first.cached.rd = true;
  first.inLibrary.rd = true;
  first.cacheVerified.rd = true;
  first.audioLanguages.push("xx");
  first.parsedTitle = "Changed";
  assert.deepEqual(readStream(merged), parseStream(merged));
});
