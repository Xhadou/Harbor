import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import { airedOnly } from "../src/lib/aired.ts";
import { localDateTimeFromIso } from "../src/lib/calendar-time.ts";
import * as releases from "../src/lib/episode-release-countdown.ts";
import { episodesFromMeta } from "../src/lib/kids-episodes.ts";
import { isLastAiredEpisode } from "../src/lib/player/last-aired-episode.ts";
import { selectQueueEpisode } from "../src/lib/queue-episode.ts";

function inZone(zone: string, run: () => void) {
  const old = process.env.TZ;
  process.env.TZ = zone;
  try {
    run();
  } finally {
    if (old === undefined) delete process.env.TZ;
    else process.env.TZ = old;
  }
}

/** The library calendar with Cinemeta's episodes, in the zone the process stands in. */
async function calendar(videos: unknown[], month: number) {
  const code = ts.transpileModule(readFileSync("src/lib/calendar-library.ts", "utf8"), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const nothing = async () => null;
  const mocks: Record<string, unknown> = {
    "./cinemeta": { meta: async () => ({ id: "tt100", name: "Series", videos }) },
    "./calendar-time": { localDateTimeFromIso },
    "./providers/anime-mapping": { imdbToKitsu: nothing, tmdbTvToKitsu: nothing },
    "./providers/anime-franchise-root": { franchiseRoot: async (id: string) => id },
  };
  const exports: Record<string, any> = {};
  new Function("require", "exports", code)((id: string) => mocks[id] ?? {}, exports);
  return exports.resolveSavedCalendar(
    [{ id: "tt100", type: "series", name: "Series", mtime: 0, temp: false }],
    new Date().getFullYear(),
    month,
    { tmdbKey: "" },
  );
}

for (const zone of ["America/New_York", "Asia/Tokyo"]) {
  test(`an episode's day is the same day in ${zone}`, async () => {
    const old = process.env.TZ;
    process.env.TZ = zone;
    try {
      const now = new Date();
      const at = `${now.getFullYear()}-${String(now.getMonth() + 1).padStart(2, "0")}`;
      const rows = await calendar(
        [
          { season: 1, episode: 1, released: `${at}-15T00:00:00.000Z` },
          { season: 1, episode: 2, released: `${at}-16` },
          { season: 1, episode: 3, released: `${at}-18T02:30:00.000Z` },
        ],
        now.getMonth(),
      );
      assert.deepEqual(
        rows.map((r: { releaseDate: string }) => r.releaseDate),
        // One with its time of day falls on its day here.
        [`${at}-15`, `${at}-16`, zone === "Asia/Tokyo" ? `${at}-18` : `${at}-17`],
      );
      assert.deepEqual(
        rows.map((r: { releaseAtMs?: number }) => r.releaseAtMs == null),
        [true, true, false],
      );
    } finally {
      if (old === undefined) delete process.env.TZ;
      else process.env.TZ = old;
    }
  });

  test(`a day alone begins at midnight in ${zone}, an exact time stays a moment`, () =>
    inZone(zone, () => {
      const midnight = new Date(2026, 11, 29).getTime();
      for (const day of ["2026-12-29", "2026-12-29T00:00:00.000Z", "2026-12-29T00:00Z"])
        assert.equal(releases.releaseInstant(day), midnight);
      const exact = "2026-12-28T07:00:00.000Z";
      assert.equal(releases.releaseInstant(exact), Date.parse(exact));
      for (const none of [null, undefined, "", "soon"])
        assert.ok(Number.isNaN(releases.releaseInstant(none)));
    }));

  test(`whether an episode is out goes by its day in ${zone}`, () =>
    inZone(zone, () => {
      const day = "2026-12-29T00:00:00.000Z";
      const midnight = new Date(2026, 11, 29).getTime();
      const episode = { season: 1, episode: 2, airDate: day, name: "Two" };
      const before = { season: 1, episode: 1, airDate: "2026-12-22T00:00:00.000Z", name: "One" };
      const meta = { videos: [{ season: 1, episode: 2, released: day }] } as any;
      for (const [now, out] of [
        [midnight - 60_000, false],
        [midnight, true],
      ] as const) {
        assert.equal(episodesFromMeta(meta, now).length, out ? 1 : 0);
        assert.equal(isLastAiredEpisode([before, episode], episode, now), out);
        const next = selectQueueEpisode({
          episodes: [before, episode],
          progress: null,
          isWatched: (_s, e) => e === 1,
          now,
        });
        assert.equal(next?.episode, out ? 2 : undefined);
        const real = Date.now;
        Date.now = () => now;
        try {
          assert.equal(airedOnly([before, episode], (e) => e.airDate).length, out ? 2 : 1);
        } finally {
          Date.now = real;
        }
      }
    }));
}
