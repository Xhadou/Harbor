// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
// @ts-expect-error Plain JavaScript shared with the weekly job.
import { acceptable, build, consensus, withMovement } from "../service/scripts/rankings-lib.mjs";

const work = (votes: number, extra = {}) => ({
  id: 1,
  title: "A film",
  media_type: "movie",
  vote_count: votes,
  ...extra,
});
const person = (id: number, dept: string, extra = {}) => ({
  id,
  name: `Person ${id}`,
  known_for_department: dept,
  profile_path: `/p${id}.jpg`,
  known_for: [work(500)],
  ...extra,
});

test("people with no well-known work, or adult entries, are left out", () => {
  assert.equal(acceptable(person(1, "Acting")), true);
  assert.equal(acceptable(person(2, "Acting", { known_for: [work(50)] })), false);
  assert.equal(acceptable(person(3, "Acting", { adult: true })), false);
  assert.equal(acceptable(person(4, "Acting", { known_for: [work(900, { adult: true })] })), false);
  assert.equal(acceptable(person(5, "Sound")), false);
});

test("lists are split by department, ranked in TMDB's order, and without repeats", () => {
  const { lists, manifest } = build({
    popular: [
      person(1, "Acting"),
      person(2, "Directing"),
      person(1, "Acting"),
      person(3, "Acting"),
    ],
    trending: [person(3, "Acting"), person(1, "Acting")],
    now: 42,
  });
  assert.deepEqual(
    lists["tmdb-acting-all"].map((p: { id: number; rank: number }) => [p.id, p.rank]),
    [
      [1, 1],
      [3, 2],
    ],
  );
  assert.deepEqual(
    lists["trending-acting-all"].map((p: { id: number }) => p.id),
    [3, 1],
  );
  assert.deepEqual(
    lists["tmdb-directing-all"].map((p: { id: number }) => p.id),
    [2],
  );
  assert.equal(lists["tmdb-writing-all"], undefined);
  assert.deepEqual(manifest.sources, ["trending", "tmdb", "consensus"]);
  assert.equal(manifest.computedAt, 42);
  assert.deepEqual(manifest.countries, []);
});

test("the consensus puts someone high in both lists above someone high in one", () => {
  const a = { id: 1, name: "A", profilePath: null, knownFor: [] };
  const b = { id: 2, name: "B", profilePath: null, knownFor: [] };
  const c = { id: 3, name: "C", profilePath: null, knownFor: [] };
  const out = consensus(
    [
      ["trending", [b, a, c]],
      ["tmdb", [a, b]],
    ],
    "Acting",
  );
  assert.deepEqual(
    out.map((p: { id: number }) => p.id),
    [1, 2, 3],
  );
  assert.deepEqual(out[2].blendSources, ["trending"]);
});

test("movement is up when a person climbed, null when new, and absent without a last list", () => {
  const now = [
    { id: 1, rank: 1 },
    { id: 2, rank: 2 },
    { id: 3, rank: 3 },
  ];
  assert.deepEqual(withMovement(now, undefined), now);
  const moved = withMovement(now, [
    { id: 2, rank: 1 },
    { id: 1, rank: 5 },
  ]);
  assert.deepEqual(
    moved.map((p: { delta: number | null }) => p.delta),
    [4, -1, null],
  );
});
