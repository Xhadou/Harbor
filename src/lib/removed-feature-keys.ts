// Storage keys of features that no longer exist (manga, ratings). A Mac that ran an older build
// still holds them; nothing reads them, so they are deleted once, and a backup neither writes
// nor restores them.
const REMOVED_FEATURE_KEY_PREFIXES = ["harbor.manga", "harbor.ratings.", "harbor.ratingposters."];

export const REMOVED_FEATURES_PURGED_KEY = "harbor.removed-features.purged.v1";

export function isRemovedFeatureKey(key: string): boolean {
  return REMOVED_FEATURE_KEY_PREFIXES.some((p) => key.startsWith(p));
}

/** Deletes the stale keys on the first boot that sees them and returns how many it removed. */
export function purgeRemovedFeatureKeys(): number {
  if (localStorage.getItem(REMOVED_FEATURES_PURGED_KEY) != null) return 0;
  const stale: string[] = [];
  for (let i = 0; i < localStorage.length; i++) {
    const key = localStorage.key(i);
    if (key && isRemovedFeatureKey(key)) stale.push(key);
  }
  for (const key of stale) localStorage.removeItem(key);
  try {
    localStorage.setItem(REMOVED_FEATURES_PURGED_KEY, String(Date.now()));
  } catch {
    // A full store runs the purge again next boot, which finds nothing left to delete.
  }
  return stale.length;
}
