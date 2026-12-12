// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import "./_localstorage-stub.ts";
import {
  isRemovedFeatureKey,
  purgeRemovedFeatureKeys,
  REMOVED_FEATURES_PURGED_KEY,
} from "../src/lib/removed-feature-keys.ts";

const STALE = [
  "harbor.mangafav.v1.p_a",
  "harbor.mangaread.v1.p_a",
  "harbor.manga.match.mal.v1.p_a",
  "harbor.manga.cache.v2.anilist",
  "harbor.ratings.v1.p_a",
  "harbor.ratingposters.v1",
];
const KEPT = ["harbor.favorites.v1.p_a", "harbor.settings", "harbor.library.local.v1"];

test("keys of the removed manga and ratings features are recognised, nothing else is", () => {
  for (const k of STALE) assert.equal(isRemovedFeatureKey(k), true, k);
  for (const k of KEPT) assert.equal(isRemovedFeatureKey(k), false, k);
});

test("the one-time purge deletes the stale keys once and leaves everything else", () => {
  localStorage.clear();
  for (const k of [...STALE, ...KEPT]) localStorage.setItem(k, "1");

  assert.equal(purgeRemovedFeatureKeys(), STALE.length);
  for (const k of STALE) assert.equal(localStorage.getItem(k), null, k);
  for (const k of KEPT) assert.equal(localStorage.getItem(k), "1", k);
  assert.ok(localStorage.getItem(REMOVED_FEATURES_PURGED_KEY));

  // Once it has run it does not scan again.
  localStorage.setItem("harbor.mangafav.v1.p_b", "1");
  assert.equal(purgeRemovedFeatureKeys(), 0);
  assert.equal(localStorage.getItem("harbor.mangafav.v1.p_b"), "1");
});

test("a backup ignores keys of removed features on restore", async () => {
  const { parseBackup } = await import("../src/lib/backup.ts");
  const text = JSON.stringify({
    format: "harbor-backup",
    version: 1,
    exportedAt: "2026-01-01T00:00:00.000Z",
    data: {
      "harbor.mangafav.v1.p_a": "[]",
      "harbor.ratings.v1.p_a": "{}",
      "harbor.ratingposters.v1": "{}",
      "harbor.favorites.v1.p_a": "[]",
      [REMOVED_FEATURES_PURGED_KEY]: "1",
    },
  });
  const parsed = parseBackup(text);
  assert.equal(parsed.ok, true);
  if (parsed.ok) assert.deepEqual(Object.keys(parsed.backup.data), ["harbor.favorites.v1.p_a"]);
});
