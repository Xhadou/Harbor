import assert from "node:assert/strict";
import test from "node:test";
import { mergeSkipSources } from "../src/lib/skip-intro/merge.ts";
import { splitChapterSegments } from "../src/lib/skip-intro/chapters.ts";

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

const EPISODE = 45 * 60;
const FILM = 2 * 60 * 60;

test("a titled chapter beats an overlapping database segment of its kind", () => {
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    chapters: [seg("intro", 60, 150, "chapters")],
    aniSkip: [seg("intro", 55, 145, "aniskip")],
    skipDb: [seg("intro", 58, 148, "skipdb")],
  });
  assert.deepEqual(shape(merged), [["intro", 60, 150, "chapters"]]);
});

test("a titled chapter beats a database segment of its kind that does not overlap it", () => {
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    chapters: [seg("intro", 120, 210, "chapters")],
    skipDb: [seg("intro", 0, 90, "skipdb")],
  });
  assert.deepEqual(shape(merged), [["intro", 120, 210, "chapters"]]);
});

test("lower sources never add a second segment of a kind", () => {
  // D4: a cold open puts SkipDB's intro at 120 s; IntroDB.app's 0–90 s is another release.
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    skipDb: [seg("intro", 120, 210, "skipdb")],
    introDbApp: [seg("intro", 0, 90, "introdb-app")],
  });
  assert.deepEqual(shape(merged), [["intro", 120, 210, "skipdb"]]);
});

test("each kind comes from the highest-ranked source that has one", () => {
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    aniSkip: [],
    skipDb: [seg("intro", 60, 150, "skipdb")],
    introDb: [seg("intro", 70, 160, "introdb"), seg("recap", 0, 40, "introdb")],
    introDbApp: [seg("recap", 2, 45, "introdb-app"), seg("outro", 2600, 2700, "introdb-app")],
  });
  assert.deepEqual(shape(merged), [
    ["recap", 0, 40, "introdb"],
    ["intro", 60, 150, "skipdb"],
    ["outro", 2600, 2700, "introdb-app"],
  ]);
});

test("the ranking is chapters, AniSkip, SkipDB, TheIntroDB, IntroDB.app", () => {
  const all = {
    chapters: [seg("intro", 10, 100, "chapters")],
    aniSkip: [seg("intro", 11, 101, "aniskip")],
    skipDb: [seg("intro", 12, 102, "skipdb")],
    introDb: [seg("intro", 13, 103, "introdb")],
    introDbApp: [seg("intro", 14, 104, "introdb-app")],
  } as const;
  const order = ["chapters", "aniSkip", "skipDb", "introDb", "introDbApp"] as const;
  for (let i = 0; i < order.length; i++) {
    const input: Record<string, unknown> = { durationSec: EPISODE };
    for (const name of order.slice(i)) input[name] = all[name];
    const [winner] = mergeSkipSources(input as Parameters<typeof mergeSkipSources>[0]);
    assert.equal(winner.source, all[order[i]][0].source);
  }
});

test("chapters guessed from their shape rank below every database", () => {
  const chapters = [
    { title: "Chapter 1", startSec: 0 },
    { title: "Chapter 2", startSec: 60 },
    { title: "Chapter 3", startSec: 150 },
    { title: "Chapter 4", startSec: 1380 },
  ];
  const { titled, unnamed } = splitChapterSegments(chapters, 24 * 60);
  assert.deepEqual(titled, []);
  assert.equal(unnamed[0]?.kind, "intro");
  const withDb = mergeSkipSources({
    durationSec: 24 * 60,
    chapters: titled,
    unnamedChapters: unnamed,
    aniSkip: [seg("intro", 62, 151, "aniskip")],
  });
  assert.deepEqual(
    withDb.filter((s) => s.kind === "intro").map((s) => s.source),
    ["aniskip"],
  );
  const alone = mergeSkipSources({
    durationSec: 24 * 60,
    chapters: titled,
    unnamedChapters: unnamed,
  });
  assert.deepEqual(
    alone.filter((s) => s.kind === "intro").map((s) => [s.startSec, s.endSec]),
    [[60, 150]],
  );
});

test("a titled chapter split keeps the named ones apart from the guessed ones", () => {
  const { titled, unnamed } = splitChapterSegments(
    [
      { title: "Opening", startSec: 0 },
      { title: "Part A", startSec: 90 },
      { title: "Chapter 3", startSec: 1360 },
    ],
    24 * 60,
  );
  assert.deepEqual(shape(titled), [["intro", 0, 90, "chapters"]]);
  assert.deepEqual(shape(unnamed), [["outro", 1360, 1440, "chapters"]]);
});

test("ads stay alongside the one segment per kind", () => {
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    ads: [seg("ad", 600, 630, "adcorpus"), seg("ad", 1200, 1230, "adcorpus")],
    skipDb: [seg("intro", 60, 150, "skipdb")],
  });
  assert.deepEqual(shape(merged), [
    ["intro", 60, 150, "skipdb"],
    ["ad", 600, 630, "adcorpus"],
    ["ad", 1200, 1230, "adcorpus"],
  ]);
});

test("credits that run to the end of the file are kept however long", () => {
  // D7: TheIntroDB gives film credits as `end_ms: null`, which becomes the file's end.
  const merged = mergeSkipSources({
    durationSec: FILM,
    introDb: [seg("outro", FILM - 9 * 60, FILM, "introdb")],
  });
  assert.deepEqual(shape(merged), [["outro", FILM - 540, FILM, "introdb"]]);
});

test("credits past the end of the file are clipped to it and kept", () => {
  const merged = mergeSkipSources({
    durationSec: FILM,
    skipDb: [seg("outro", FILM - 500, FILM + 30, "skipdb")],
  });
  assert.deepEqual(shape(merged), [["outro", FILM - 500, FILM, "skipdb"]]);
});

test("the 360 s cap still holds for everything that does not end the file", () => {
  const merged = mergeSkipSources({
    durationSec: FILM,
    introDb: [
      seg("intro", 0, 540, "introdb"),
      seg("recap", 600, 1000, "introdb"),
      seg("outro", FILM - 1200, FILM - 600, "introdb"),
    ],
  });
  assert.deepEqual(merged, []);
});

test("a segment that does not fit the file does not hold its kind", () => {
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    aniSkip: [seg("intro", 0, 500, "aniskip")],
    skipDb: [seg("intro", 30, 120, "skipdb")],
  });
  assert.deepEqual(shape(merged), [["intro", 30, 120, "skipdb"]]);
});

test("credits still have to start in the second half", () => {
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    skipDb: [seg("outro", 600, 700, "skipdb")],
    introDb: [seg("outro", 2600, 2700, "introdb")],
  });
  assert.deepEqual(shape(merged), [["outro", 2600, 2700, "introdb"]]);
});

test("segments of different kinds that overlap keep the higher-ranked one", () => {
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    chapters: [seg("intro", 0, 90, "chapters")],
    aniSkip: [seg("recap", 60, 120, "aniskip")],
  });
  assert.deepEqual(shape(merged), [["intro", 0, 90, "chapters"]]);
});

test("nothing below a source still being asked is taken", () => {
  // SkipDB has answered, the file's chapters are still being read: skipping SkipDB's intro now
  // would skip it again when the chapters came with other times.
  const sources = {
    durationSec: EPISODE,
    skipDb: [seg("intro", 55, 140, "skipdb")],
    introDb: [seg("recap", 0, 40, "introdb")],
  };
  assert.deepEqual(mergeSkipSources({ ...sources, pending: ["chapters"] }), []);
  assert.deepEqual(mergeSkipSources({ ...sources, pending: ["aniSkip"] }), []);
  assert.deepEqual(shape(mergeSkipSources({ ...sources, pending: ["introDb"] })), [
    ["intro", 55, 140, "skipdb"],
  ]);
  assert.deepEqual(shape(mergeSkipSources({ ...sources, pending: ["introDbApp"] })), [
    ["recap", 0, 40, "introdb"],
    ["intro", 55, 140, "skipdb"],
  ]);
});

test("a preview never stands in for the credits", () => {
  // TheIntroDB knows only the preview after the credits; IntroDB.app's credits are still wanted.
  const preview = { ...seg("outro", 2650, 2700, "introdb"), preview: true };
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    introDb: [preview],
    introDbApp: [seg("outro", 2550, 2640, "introdb-app")],
  });
  assert.deepEqual(merged, [seg("outro", 2550, 2640, "introdb-app"), preview]);
});

test("a source holds a kind only once one of its segments is kept", () => {
  // SkipDB's recap overlaps the chapters' intro and is dropped; TheIntroDB's recap elsewhere is
  // not kept from the viewer by SkipDB's claim.
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    chapters: [seg("intro", 60, 150, "chapters")],
    skipDb: [seg("recap", 100, 180, "skipdb")],
    introDb: [seg("recap", 0, 40, "introdb")],
  });
  assert.deepEqual(shape(merged), [
    ["recap", 0, 40, "introdb"],
    ["intro", 60, 150, "chapters"],
  ]);
});

test("credits longer than the cap are trusted only from the last quarter", () => {
  // An open-ended credits timing from a shorter cut: two thirds in, it would skip a third of the film.
  assert.deepEqual(
    mergeSkipSources({ durationSec: FILM, chapters: [seg("outro", FILM / 3, FILM, "chapters")] }),
    [],
  );
  assert.deepEqual(
    shape(
      mergeSkipSources({
        durationSec: FILM,
        introDb: [seg("outro", FILM - 1500, FILM, "introdb")],
      }),
    ),
    [["outro", FILM - 1500, FILM, "introdb"]],
  );
});

test("two sources that agree outvote a better-ranked one alone", () => {
  // Family Guy S6E6: SkipDB has the previous episode's intro, the other two agree.
  const merged = mergeSkipSources({
    durationSec: EPISODE,
    skipDb: [seg("intro", 20.8, 52.3, "skipdb")],
    introDb: [seg("intro", 0, 30.5, "introdb")],
    introDbApp: [seg("intro", 0.5, 31.5, "introdb-app")],
  });
  assert.deepEqual(shape(merged), [["intro", 0, 30.5, "introdb"]]);
});

test("a source another one backs, and the file's own chapters, are never outvoted", () => {
  const backed = mergeSkipSources({
    durationSec: EPISODE,
    skipDb: [seg("intro", 0, 31, "skipdb")],
    introDb: [seg("intro", 0, 30, "introdb")],
    introDbApp: [seg("intro", 22, 52, "introdb-app")],
  });
  assert.deepEqual(shape(backed), [["intro", 0, 31, "skipdb"]]);
  const titled = mergeSkipSources({
    durationSec: EPISODE,
    chapters: [seg("intro", 60, 150, "chapters")],
    skipDb: [seg("intro", 0, 90, "skipdb")],
    introDb: [seg("intro", 1, 91, "introdb")],
  });
  assert.deepEqual(shape(titled), [["intro", 60, 150, "chapters"]]);
});
