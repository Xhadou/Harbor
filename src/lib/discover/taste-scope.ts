import {
  activeScopedProfileId,
  isNuvioProviderActive,
  primaryProfileId,
} from "@/lib/active-profile-id";

/**
 * Discover's learned taste and the feed's thumbs belong to one profile. The app does not
 * reload on a profile switch, so the stores re-read through this when the profile changes.
 */
export function tasteProfileId(): string {
  return activeScopedProfileId() || "default";
}

/** Who inherits what was learned before taste was kept per profile: the primary profile. */
function tasteMigrationTarget(): string {
  if (isNuvioProviderActive()) return "nuvio-1";
  return primaryProfileId() || tasteProfileId();
}

/**
 * Moves the device-wide value (the first legacy key that holds one) to the primary
 * profile's key, then removes every legacy key. Removal only follows a successful write,
 * and an existing per-profile value is never overwritten.
 */
export function migrateDeviceTaste(legacyKeys: string[], prefix: string): void {
  try {
    let raw: string | null = null;
    for (const key of legacyKeys) {
      raw = localStorage.getItem(key);
      if (raw != null) break;
    }
    if (raw == null) return;
    const target = prefix + tasteMigrationTarget();
    if (localStorage.getItem(target) == null) localStorage.setItem(target, raw);
    for (const key of legacyKeys) localStorage.removeItem(key);
  } catch {
    /* Keep the legacy value; the next load tries again. */
  }
}

const scopeEvents = [
  "harbor:active-profile-changed",
  "harbor:profiles-updated",
  "harbor:nuvio-profile-changed",
  "harbor:nuvio-state-changed",
  "harbor:account-provider-changed",
];

/** Calls `fn` with the old profile id whenever the taste profile actually changes. Returns a stop. */
export function onTasteProfileChange(fn: (previous: string) => void): () => void {
  if (typeof window === "undefined" || typeof window.addEventListener !== "function") {
    return () => {};
  }
  let current = tasteProfileId();
  const check = () => {
    const next = tasteProfileId();
    if (next === current) return;
    const previous = current;
    current = next;
    fn(previous);
  };
  for (const event of scopeEvents) window.addEventListener(event, check);
  return () => {
    for (const event of scopeEvents) window.removeEventListener(event, check);
  };
}

const migratedPrefixes = new Set<string>();

/**
 * The active profile's key in a store kept per profile (`prefix` + profile id). The first
 * call for a prefix moves the device-wide value to the primary first.
 */
export function tasteKey(prefix: string, legacyKeys: string[]): string {
  if (!migratedPrefixes.has(prefix)) {
    migratedPrefixes.add(prefix);
    migrateDeviceTaste(legacyKeys, prefix);
  }
  return prefix + tasteProfileId();
}
