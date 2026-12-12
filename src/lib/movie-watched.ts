import {
  isNuvioProviderActive,
  nuvioWatchedScope,
  canPersistWatched,
  watchedStoreProfileId as activeProfileId,
  primaryProfileId,
  getNuvioActiveSlot,
} from "./active-profile-id";
import { useSyncExternalStore } from "react";
import { persistCritical } from "./storage-recovery";

const KEY_PREFIX = "harbor.moviewatched.v1.";
const LEGACY_KEY = "harbor.moviewatched.v1";
// When each film was marked here (clean id -> epoch ms), kept beside the set it belongs to.
const TIMES_PREFIX = "harbor.moviewatched.at.v1.";
const LEGACY_TIMES_KEY = "harbor.moviewatched.at.v1";

const subs = new Set<() => void>();
let version = 0;
let cache: Set<string> | null = null;

export function movieWatchedStoreKey(slotOrProfile?: string | number): string {
  if (isNuvioProviderActive()) {
    const slot =
      slotOrProfile != null ? Number(slotOrProfile) || getNuvioActiveSlot() : getNuvioActiveSlot();
    return `harbor.moviewatched.${nuvioWatchedScope(slot)}`;
  }
  const id = slotOrProfile ? String(slotOrProfile) : activeProfileId();
  return id ? KEY_PREFIX + id : LEGACY_KEY;
}

function storeKey(): string {
  return movieWatchedStoreKey();
}

/** Null under Nuvio, whose marks are rebuilt from its own cloud and are never un-set by a pull. */
function markTimesKey(slotOrProfile?: string | number): string | null {
  if (isNuvioProviderActive()) return null;
  const id = slotOrProfile ? String(slotOrProfile) : activeProfileId();
  return id ? TIMES_PREFIX + id : LEGACY_TIMES_KEY;
}

function cleanMovieId(metaId: string): string {
  return metaId.replace(/^(movie|tmdb|series):/, "").trim();
}

function readMarkTimes(key: string): Record<string, number> {
  try {
    const raw: unknown = JSON.parse(localStorage.getItem(key) ?? "null");
    const out: Record<string, number> = {};
    if (raw && typeof raw === "object" && !Array.isArray(raw)) {
      for (const [id, at] of Object.entries(raw)) {
        if (typeof at === "number" && Number.isFinite(at)) out[id] = at;
      }
    }
    return out;
  } catch {
    return {};
  }
}

function recordMarkTime(metaId: string, watched: boolean, profileOrSlot?: string | number): void {
  const key = markTimesKey(profileOrSlot);
  if (!key) return;
  const times = readMarkTimes(key);
  const clean = cleanMovieId(metaId);
  if (watched) times[clean] = Date.now();
  else if (clean in times) delete times[clean];
  else return;
  if (Object.keys(times).length === 0) {
    try {
      localStorage.removeItem(key);
    } catch {}
    return;
  }
  persistCritical(key, JSON.stringify(times));
}

/** When this film was marked watched here, or undefined for a mark made before times were kept. */
export function movieWatchedMarkTime(metaId: string): number | undefined {
  const key = markTimesKey();
  return key ? readMarkTimes(key)[cleanMovieId(metaId)] : undefined;
}

function migrateLegacy(): void {
  if (isNuvioProviderActive()) return;
  try {
    const legacy = localStorage.getItem(LEGACY_KEY);
    if (!legacy) return;
    const pid = primaryProfileId();
    if (!pid) return;
    const perKey = KEY_PREFIX + pid;
    if (!localStorage.getItem(perKey)) localStorage.setItem(perKey, legacy);
    localStorage.removeItem(LEGACY_KEY);
    const legacyTimes = localStorage.getItem(LEGACY_TIMES_KEY);
    if (legacyTimes) {
      if (!localStorage.getItem(TIMES_PREFIX + pid)) {
        localStorage.setItem(TIMES_PREFIX + pid, legacyTimes);
      }
      localStorage.removeItem(LEGACY_TIMES_KEY);
    }
  } catch {
    /* noop */
  }
}

let currentScope = "";

function load(): Set<string> {
  const sk = storeKey();
  if (cache && currentScope === sk) return cache;
  currentScope = sk;
  migrateLegacy();
  try {
    const arr = JSON.parse(localStorage.getItem(sk) ?? "[]");
    cache = new Set(
      Array.isArray(arr) ? arr.filter((x): x is string => typeof x === "string") : [],
    );
  } catch {
    cache = new Set();
  }
  return cache;
}

function persist(next: Set<string>, sk = storeKey()): void {
  if (!canPersistWatched()) return;
  if (sk === storeKey()) {
    currentScope = sk;
    cache = next;
    version += 1;
  }
  persistCritical(sk, JSON.stringify([...next]));
  for (const fn of subs) fn();
}

/** Apply one verified Nuvio snapshot without quadratic storage writes. */
export function reconcileNuvioMovieWatched(
  slot: number,
  serverIds: ReadonlySet<string>,
  accountId: string,
  preserveIds?: ReadonlySet<string>,
): void {
  if (!accountId) return;
  const key = `harbor.moviewatched.${nuvioWatchedScope(slot, accountId)}`;
  let previous: string[] = [];
  try {
    const parsed: unknown = JSON.parse(localStorage.getItem(key) ?? "[]");
    if (Array.isArray(parsed))
      previous = parsed.filter((id): id is string => typeof id === "string");
  } catch {
    // Replace malformed cache with the verified cloud state.
  }
  const next = new Set(serverIds);
  if (preserveIds) {
    for (const id of preserveIds) next.add(id);
  }
  if (previous.length === next.size && previous.every((id) => next.has(id))) return;
  persistCritical(key, JSON.stringify([...next]));
  if (storeKey() === key) {
    currentScope = key;
    cache = next;
  }
  version += 1;
  for (const fn of subs) fn();
}

export function isMovieWatchedLocal(
  metaId: string,
  altIds?: Array<string | null | undefined>,
): boolean {
  const set = load();
  const clean = metaId.replace(/^(movie|tmdb|series):/, "").trim();
  const variants = [metaId, clean, `movie:${clean}`, `tmdb:${clean}`];
  for (const v of variants) {
    if (set.has(v)) return true;
  }
  if (altIds) {
    for (const alt of altIds) {
      if (alt) {
        const altClean = alt.replace(/^(movie|tmdb|series):/, "").trim();
        for (const av of [alt, altClean, `movie:${altClean}`, `tmdb:${altClean}`]) {
          if (set.has(av)) return true;
        }
      }
    }
  }
  return false;
}

export function movieWatchedIds(): Set<string> {
  return load();
}

const EMPTY_MOVIE_WATCHED_IDS: Set<string> = new Set();

export function useMovieWatchedIds(): Set<string> {
  return useSyncExternalStore(subscribeMovieWatched, load, () => EMPTY_MOVIE_WATCHED_IDS);
}

export function setMovieWatchedLocal(
  metaId: string,
  watched: boolean,
  profileOrSlot?: string | number,
): void {
  const sk = movieWatchedStoreKey(profileOrSlot);
  let s: Set<string>;
  if (sk === storeKey() && cache) {
    s = cache;
  } else {
    try {
      const arr = JSON.parse(localStorage.getItem(sk) ?? "[]");
      s = new Set(Array.isArray(arr) ? arr.filter((x): x is string => typeof x === "string") : []);
    } catch {
      s = new Set();
    }
  }
  const clean = metaId.replace(/^(movie|tmdb|series):/, "").trim();
  const variants = Array.from(new Set([metaId, clean, `movie:${clean}`, `tmdb:${clean}`]));
  const next = new Set(s);
  for (const v of variants) {
    if (watched) next.add(v);
    else next.delete(v);
  }
  persist(next, sk);
  if (canPersistWatched()) recordMarkTime(metaId, watched, profileOrSlot);
}

export function setMovieWatchedLocalAcknowledged(
  metaId: string,
  watched: boolean,
  profileOrSlot?: string | number,
): void {
  if (!canPersistWatched()) return;
  const sk = movieWatchedStoreKey(profileOrSlot);
  let s: Set<string>;
  if (sk === storeKey() && cache) {
    s = cache;
  } else {
    try {
      const arr = JSON.parse(localStorage.getItem(sk) ?? "[]");
      s = new Set(Array.isArray(arr) ? arr.filter((x): x is string => typeof x === "string") : []);
    } catch {
      s = new Set();
    }
  }
  const clean = metaId.replace(/^(movie|tmdb|series):/, "").trim();
  const variants = Array.from(new Set([metaId, clean, `movie:${clean}`, `tmdb:${clean}`]));
  const next = new Set(s);
  for (const v of variants) {
    if (watched) next.add(v);
    else next.delete(v);
  }
  localStorage.setItem(sk, JSON.stringify([...next]));
  recordMarkTime(metaId, watched, profileOrSlot);
  if (sk === storeKey()) {
    currentScope = sk;
    cache = next;
    version += 1;
    for (const fn of subs) fn();
  }
}

export function subscribeMovieWatched(fn: () => void): () => void {
  subs.add(fn);
  return () => {
    subs.delete(fn);
  };
}

export function movieWatchedVersion(): number {
  return version;
}

export function clearMovieWatched(profileOrSlot?: string | number): void {
  const sk = movieWatchedStoreKey(profileOrSlot);
  try {
    localStorage.removeItem(sk);
    const timesKey = markTimesKey(profileOrSlot);
    if (timesKey) localStorage.removeItem(timesKey);
    if (profileOrSlot == null) {
      localStorage.removeItem(LEGACY_KEY);
      localStorage.removeItem(LEGACY_TIMES_KEY);
    }
  } catch {}
  currentScope = "";
  cache = null;
  version += 1;
  for (const fn of subs) fn();
}

export function clearAllNuvioMovieWatched(): void {
  try {
    const toRemove: string[] = [];
    for (let i = 0; i < localStorage.length; i++) {
      const k = localStorage.key(i);
      if (
        k &&
        (k.startsWith("harbor.moviewatched.nuvio.v1.") ||
          k.startsWith("harbor.moviewatched.nuvio."))
      ) {
        toRemove.push(k);
      }
    }
    for (const k of toRemove) localStorage.removeItem(k);
  } catch {}
  currentScope = "";
  cache = null;
  version += 1;
  for (const fn of subs) fn();
}

export function resetMovieWatchedCache(): void {
  currentScope = "";
  cache = null;
  version += 1;
  for (const fn of subs) fn();
}

if (typeof window !== "undefined") {
  const onReset = () => {
    currentScope = "";
    cache = null;
    version += 1;
    for (const fn of subs) fn();
  };
  window.addEventListener("harbor:active-profile-changed", onReset);
  window.addEventListener("harbor:profiles-updated", onReset);
  window.addEventListener("harbor:account-provider-changed", onReset);
  window.addEventListener("harbor:nuvio-profile-changed", onReset);
  window.addEventListener("harbor:nuvio-state-changed", onReset);
  window.addEventListener("harbor:watched-changed", onReset);
}
