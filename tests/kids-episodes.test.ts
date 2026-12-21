import assert from "node:assert/strict";
import test from "node:test";
import type { Meta } from "../src/lib/cinemeta";
import { episodesFromMeta } from "../src/lib/kids-episodes";

const show = (videos: Meta["videos"]) =>
  ({ id: "tt1", type: "series", name: "Show", videos }) as Meta;

test("a title's own episodes come in order, without specials or what isn't out yet", () => {
  const now = Date.parse("2026-12-21");
  const list = episodesFromMeta(
    show([
      { season: 2, episode: 1, name: "Two one" },
      { season: 1, number: 2, title: "One two", thumbnail: "https://x/2.jpg" },
      { season: 0, episode: 1, name: "Special" },
      { season: 1, episode: 1, name: "One one", released: "2020-01-01" },
      { season: 2, episode: 2, name: "Next year", released: "2027-01-01" },
    ]),
    now,
  );
  assert.deepEqual(list, [
    { season: 1, episode: 1, name: "One one", still: null },
    { season: 1, episode: 2, name: "One two", still: "https://x/2.jpg" },
    { season: 2, episode: 1, name: "Two one", still: null },
  ]);
  assert.deepEqual(episodesFromMeta(null), []);
});
