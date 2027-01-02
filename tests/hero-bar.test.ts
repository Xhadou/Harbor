// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";

import type { Meta } from "../src/lib/cinemeta.ts";
import { heroTurns, heroWatchable, heroWorthy } from "../src/lib/feed/hero-bar.ts";

const NOW = Date.UTC(2027, 0, 2);
const title = (id: number, name: string, date: string, more: Partial<Meta> = {}): Meta => ({
  id: `tmdb:movie:${id}`,
  type: "movie",
  name,
  background: "/b",
  releaseDate: date,
  imdbRating: "7.5",
  voteCount: 900,
  ...more,
});
const releases: Record<string, Array<[number, string]>> = {
  "2": [[3, "2026-12-18"]],
  "3": [
    [3, "2026-11-01"],
    [4, "2026-12-20"],
  ],
  "4": [[4, "2027-01-09"]],
};
const asked: string[] = [];
const ask = {
  now: NOW,
  releases: async (number: string) => {
    asked.push(number);
    return (releases[number] ?? []).map(([type, date]) => ({ type, release_date: date }));
  },
  movieId: async () => null,
};
const names = (list: Meta[]) => list.map((m) => m.name).sort();

test("only what can be watched at home and is well thought of stands large", async () => {
  const films = [
    title(1, "Old", "2024-05-01"),
    title(2, "In cinemas", "2026-12-18"),
    title(3, "Home already", "2026-11-01"),
    title(4, "Home next week", "2026-11-02"),
    title(5, "Not out", "2027-05-01"),
    title(6, "Disliked", "2024-05-01", { imdbRating: "5.9" }),
    title(7, "Hardly seen", "2024-05-01", { voteCount: 12 }),
  ];
  const show = (id: number, name: string, date: string, more: Partial<Meta> = {}) =>
    title(id, name, date, { id: `tmdb:tv:${id}`, type: "series", ...more });
  const shows = [
    show(11, "Drama", "2020-01-01"),
    show(12, "Talk", "2020-01-01", { genres: ["Talk"] }),
    show(13, "Soap", "2020-01-01", { genres: ["Soap"] }),
    show(14, "New series", "2026-12-01", { voteCount: 25 }),
    show(15, "Old and unseen", "2020-01-01", { voteCount: 25 }),
    show(16, "Not aired", "2027-02-01"),
  ];
  assert.deepEqual(names(await heroWorthy(films, ask)), ["Home already", "Old"]);
  assert.deepEqual(names(await heroWorthy(shows, ask)), ["Drama", "New series"]);
  assert.ok(!asked.includes("1"), "a film long out of cinemas is not asked about");
});

test("another day starts at another title", async () => {
  const films = [1, 2, 3, 4, 5].map((n) => title(n, `F${n}`, "2024-05-01"));
  const first = async (days: number) =>
    (await heroWorthy(films, { ...ask, now: NOW + days * 86_400_000 }))[0].name;
  assert.equal(await first(0), await first(0));
  assert.notEqual(await first(0), await first(1));
});

test("without a TMDB answer a film has to have been out for a while", async () => {
  const film = (name: string, more: Partial<Meta>): Meta => ({
    id: `tt-${name}`,
    type: "movie",
    name,
    ...more,
  });
  const got = await heroWatchable(
    [
      film("Old", { releaseDate: "2024-05-01" }),
      film("New", { releaseDate: "2026-12-18" }),
      film("This year", { releaseInfo: "2027" }),
      film("Years ago", { releaseInfo: "2019" }),
      film("Poor", { releaseInfo: "2019", imdbRating: "4.8" }),
    ],
    ask,
  );
  assert.deepEqual(names(got), ["Old", "Years ago"]);
});

test("each list gives its turn until there are enough", () => {
  const m = (id: string) => title(1, id, "2024-01-01", { id });
  const got = heroTurns([[m("a"), m("b")], [m("c")], [m("a"), m("d")]], 4);
  assert.deepEqual(
    got.map((x) => x.id),
    ["a", "c", "d", "b"],
  );
});
