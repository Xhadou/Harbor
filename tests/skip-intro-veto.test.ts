import assert from "node:assert/strict";
import test from "node:test";
import { mergeSkipSources } from "../src/lib/skip-intro/merge.ts";
import { fakeFetch, loadProvider } from "./helpers/skip-intro-provider.ts";

type Kind = "intro" | "outro" | "recap" | "ad";
type Source = "aniskip" | "introdb" | "skipdb" | "introdb-app" | "chapters" | "adcorpus";

const seg = (kind: Kind, startSec: number, endSec: number, source: Source) => ({
  kind,
  startSec,
  endSec,
  source,
});
const shape = (list: { kind: string; startSec: number; endSec: number; source: string }[]) =>
  list.map((s) => [s.kind, s.startSec, s.endSec, s.source]);

const EPISODE = 2960;

// Shapes as SkipDB answered for Breaking Bad S1E2 on 2026-12-16.
const outOfRange = {
  segments: {
    intro: {
      start_ms: 315000,
      end_ms: 331000,
      adjusted: false,
      offset_ms: 59000,
      match: "out-of-range",
      confidence: 0.6,
    },
    recap: null,
    outro: {
      start_ms: 2850000,
      end_ms: 2901000,
      adjusted: false,
      offset_ms: 59000,
      match: "out-of-range",
      confidence: 0.6,
    },
    preview: null,
  },
};
const shifted = {
  segments: {
    intro: {
      start_ms: 309000,
      end_ms: 325000,
      adjusted: true,
      offset_ms: -6000,
      match: "shifted",
      confidence: 0.82,
    },
    recap: null,
    outro: {
      start_ms: 2844000,
      end_ms: 2895000,
      adjusted: true,
      offset_ms: -6000,
      match: "shifted",
      confidence: 0.82,
    },
    preview: null,
  },
};

function skipDbWith(body: unknown, status = 200) {
  const net = fakeFetch(() => ({ status, body }));
  return { net, skipdb: loadProvider("src/lib/skip-intro/skipdb.ts", net.safeFetch) };
}

test("SkipDB reports out-of-range per kind instead of dropping it silently", async () => {
  const { net, skipdb } = skipDbWith(outOfRange);
  const result = await skipdb.fetchSkipDbSegments("tt0903747", { season: 1, episode: 2 }, EPISODE);
  assert.equal(net.requests[0].searchParams.get("duration"), String(EPISODE));
  assert.deepEqual(result.segments, []);
  assert.deepEqual([...result.outOfRange].sort(), ["intro", "outro"]);
});

test("SkipDB's own shift is undone, so an intro ends when it really does", async () => {
  const { skipdb } = skipDbWith(shifted);
  const result = await skipdb.fetchSkipDbSegments("tt0903747", { season: 1, episode: 2 }, 2895);
  assert.deepEqual(result.outOfRange, []);
  assert.deepEqual(shape(result.segments), [
    ["intro", 315, 331, "skipdb"],
    ["outro", 2850, 2901, "skipdb"],
  ]);
});

test("a low-confidence answer is dropped but is not a veto", async () => {
  const { skipdb } = skipDbWith({
    segments: { intro: { start_ms: 1000, end_ms: 60000, match: "exact", confidence: 0.2 } },
  });
  const result = await skipdb.fetchSkipDbSegments("tt1", undefined, EPISODE);
  assert.deepEqual(result, { segments: [], outOfRange: [] });
});

test("an out-of-range kind is dropped from TheIntroDB and IntroDB.app", () => {
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    skipDbOutOfRange: ["intro"],
    introDb: [seg("intro", 315, 331, "introdb"), seg("recap", 0, 40, "introdb")],
    introDbApp: [seg("intro", 300, 340, "introdb-app"), seg("outro", 2850, 2901, "introdb-app")],
  });
  assert.deepEqual(shape(merged), [
    ["recap", 0, 40, "introdb"],
    ["outro", 2850, 2901, "introdb-app"],
  ]);
});

test("the veto leaves sources that check the length, and the file's chapters, alone", () => {
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    skipDbOutOfRange: ["intro", "outro"],
    aniSkip: [seg("intro", 374, 390, "aniskip")],
    introDb: [seg("intro", 315, 331, "introdb")],
    unnamedChapters: [seg("outro", 2880, 2960, "chapters")],
  });
  assert.deepEqual(shape(merged), [
    ["intro", 374, 390, "aniskip"],
    ["outro", 2880, 2960, "chapters"],
  ]);
});

test("without a known length there is no veto", () => {
  const merged = mergeSkipSources({
    durationSec: 0,
    skipDbOutOfRange: ["intro"],
    introDb: [seg("intro", 315, 331, "introdb")],
  });
  assert.deepEqual(shape(merged), [["intro", 315, 331, "introdb"]]);
});

test("a preview is marked as one, and out of range it vetoes no credits", async () => {
  const net = fakeFetch(() => ({
    status: 200,
    body: {
      segments: {
        preview: { start_ms: 2650000, end_ms: 2700000, match: "out-of-range", confidence: 0.9 },
        outro: { start_ms: 2550000, end_ms: 2640000, match: "exact", confidence: 0.9 },
      },
    },
  }));
  const skipdb = loadProvider("src/lib/skip-intro/skipdb.ts", net.safeFetch);
  const got = await skipdb.fetchSkipDbSegments("tt0903747", { season: 1, episode: 2 }, EPISODE);
  assert.deepEqual(got.outOfRange, []);
  assert.deepEqual(
    got.segments.map((s: any) => [s.kind, s.startSec, s.preview ?? false]),
    [["outro", 2550, false]],
  );

  const marked = loadProvider(
    "src/lib/skip-intro/skipdb.ts",
    fakeFetch(() => ({
      status: 200,
      body: { segments: { preview: { start_ms: 2650000, end_ms: 2700000, confidence: 0.9 } } },
    })).safeFetch,
  );
  const previews = await marked.fetchSkipDbSegments(
    "tt0903747",
    { season: 1, episode: 2 },
    EPISODE,
  );
  assert.equal(previews.segments[0].preview, true);

  const introdb = loadProvider(
    "src/lib/skip-intro/theintrodb.ts",
    fakeFetch(() => ({
      status: 200,
      body: {
        credits: [{ start_ms: 2550000, end_ms: null }],
        preview: [{ start_ms: 2650000, end_ms: 2700000 }],
      },
    })).safeFetch,
  );
  const spans = await introdb.fetchIntroDbSegments("tt0903747", { season: 1, episode: 2 }, EPISODE);
  assert.deepEqual(
    spans.map((s: any) => [s.startSec, s.preview ?? false]),
    [
      [2550, false],
      [2650, true],
    ],
  );
});
