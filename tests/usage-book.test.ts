import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

import {
  addUse,
  dayOf,
  foldBook,
  forgetProfile,
  newBook,
  readBook,
  sumOf,
  titlesOf,
  type UsageBook,
  type UsageLine,
  type UsagePeriod,
} from "../src/lib/usage/book.ts";
import {
  dueFilms,
  fitsLimit,
  savedTitles,
  type DeleteWatched,
  type SavedFilm,
} from "../src/lib/usage/storage-rules.ts";

// The Swift and Kotlin apps answer the same file: UsageTests.swift, UsageBookTest.kt.
const said = JSON.parse(
  readFileSync(
    new URL("../macos/Harbor/Tests/HarborKitTests/Fixtures/usage.json", import.meta.url),
    "utf8",
  ),
) as {
  today: string;
  since: string;
  profile: string;
  adds: (UsageLine & { name?: string })[];
  foldedDays: string[];
  sums: Record<UsagePeriod, Record<string, unknown>>;
  titles: Partial<Record<UsagePeriod, unknown[]>>;
  saved: SavedFilm[];
  savedTitles: unknown[];
  due: [DeleteWatched, number, string[], string[]][];
  fits: [number, number, number | null, boolean][];
};

const book = (): UsageBook =>
  said.adds.reduce(
    (b, { name, ...line }) => addUse(b, line, name ? { name } : undefined),
    newBook(said.since),
  );

test("sums and titles, before and after old days are folded", () => {
  const folded = foldBook(book(), said.today);
  assert.deepEqual(
    folded.lines.map((l) => l.day),
    said.foldedDays,
  );
  for (const b of [book(), folded]) {
    for (const [period, want] of Object.entries(said.sums)) {
      const { total, ...sum } = sumOf(b, period as UsagePeriod, said.today);
      assert.deepEqual(sum, want);
      assert.equal(total, sum.received + sum.sent);
    }
    for (const [period, want] of Object.entries(said.titles)) {
      assert.deepEqual(
        titlesOf(b, period as UsagePeriod, said.today, said.profile).map((t) => [
          t.id,
          t.quality,
          t.total,
          t.perHour,
        ]),
        want,
      );
    }
  }
});

test("a book comes back as it was kept, and a damaged one doesn't", () => {
  const b = book();
  assert.deepEqual(readBook(JSON.stringify(b)), b);
  const text = JSON.stringify(b);
  for (const bad of [
    "",
    "null",
    "[]",
    text.slice(0, 200),
    text.replace('"received":1000', '"received":-1'),
    text.replace('"kind":"film"', '"kind":"song"'),
    text.replace('"since":"2025', '"since":"long ago'),
  ])
    assert.equal(readBook(bad), null, bad.slice(0, 40));
});

test("a profile that is gone leaves only its sums", () => {
  const before = book();
  const after = forgetProfile(before, "p1");
  assert.deepEqual(sumOf(after, "all", said.today), sumOf(before, "all", said.today));
  assert.deepEqual(titlesOf(after, "all", said.today, "p1"), []);
  assert.deepEqual(Object.keys(after.titles), ["tt4"]);
  assert.ok(!after.lines.some((line) => line.profile === "p1"));
});

test("a day is the viewer's own", () => {
  assert.equal(dayOf(new Date(2026, 11, 30, 23, 59, 59)), "2026-12-30");
  assert.equal(dayOf(new Date(2026, 11, 31, 0, 0, 0)), "2026-12-31");
  assert.equal(dayOf(new Date(2027, 0, 1)), "2027-01-01");
});

test("making room", () => {
  assert.deepEqual(
    savedTitles(said.saved).map((t) => [t.id, t.bytes, t.count, t.watched]),
    said.savedTitles,
  );
  for (const [rule, now, playing, want] of said.due)
    assert.deepEqual(dueFilms(said.saved, rule, "p1", now, new Set(playing)), want);
  for (const [bytes, used, limit, want] of said.fits)
    assert.equal(fitsLimit(bytes, used, limit), want);
});
