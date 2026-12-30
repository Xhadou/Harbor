import { useSyncExternalStore } from "react";
import { separateLibraryScope } from "@/lib/cw-profile";
import { setItemWithRecovery } from "@/lib/storage-recovery";

/**
 * Profiles that share one Stremio login share one cloud library: Stremio has no
 * sub-profiles. With "Keep each profile's library separate" on, the cloud stays the
 * union (stremio.com still shows everything) and Harbor records, per profile, which
 * titles that profile put in its library. Views filter the cloud through these records.
 *
 * A title nobody has a record for belongs to the profile holding the login (the primary,
 * unless the role was handed on since), so turning this on leaves the existing library
 * there and starts every other profile empty.
 */
export const LIB_OWNER_PREFIX = "harbor.libowner.v1.";
export const LIB_OWNER_MAX = 1200;

export type LibOwnerEntry = { on: boolean; t: number };
export type LibOwnerMap = Record<string, LibOwnerEntry>;

const cache = new Map<string, LibOwnerMap>();
const listeners = new Set<() => void>();
let version = 0;

function emit(): void {
  version += 1;
  for (const fn of listeners) fn();
}

export function normalizeLibOwners(raw: unknown): LibOwnerMap {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return {};
  const out: LibOwnerMap = {};
  for (const [id, value] of Object.entries(raw as Record<string, unknown>)) {
    if (!id || !value || typeof value !== "object") continue;
    const v = value as Record<string, unknown>;
    if (typeof v.on !== "boolean") continue;
    out[id] = { on: v.on, t: typeof v.t === "number" ? v.t : 0 };
  }
  return out;
}

/** Keeps the most recent records. Removals are kept too: they are what hides a title. */
export function capLibOwners(map: LibOwnerMap, max = LIB_OWNER_MAX): LibOwnerMap {
  const keys = Object.keys(map);
  if (keys.length <= max) return map;
  keys.sort((a, b) => map[b].t - map[a].t);
  const out: LibOwnerMap = {};
  for (const k of keys.slice(0, max)) out[k] = map[k];
  return out;
}

/** Per title, the later record wins. Two devices of one profile never lose each other's adds. */
export function mergeLibOwners(local: unknown, incoming: unknown): LibOwnerMap {
  const out: LibOwnerMap = { ...normalizeLibOwners(local) };
  for (const [id, entry] of Object.entries(normalizeLibOwners(incoming))) {
    const mine = out[id];
    if (!mine || entry.t > mine.t) out[id] = entry;
  }
  return capLibOwners(out);
}

export function readLibOwners(profileId: string): LibOwnerMap {
  if (!profileId) return {};
  const hit = cache.get(profileId);
  if (hit) return hit;
  let map: LibOwnerMap = {};
  try {
    const raw = localStorage.getItem(LIB_OWNER_PREFIX + profileId);
    map = normalizeLibOwners(raw ? JSON.parse(raw) : null);
  } catch {
    map = {};
  }
  cache.set(profileId, map);
  return map;
}

export function replaceLibOwners(profileId: string, map: LibOwnerMap): boolean {
  if (!profileId) return false;
  const next = capLibOwners(normalizeLibOwners(map));
  if (!setItemWithRecovery(LIB_OWNER_PREFIX + profileId, JSON.stringify(next))) return false;
  cache.set(profileId, next);
  emit();
  return true;
}

function entryFor(map: LibOwnerMap, ids: readonly string[]): LibOwnerEntry | null {
  let best: LibOwnerEntry | null = null;
  for (const id of ids) {
    const e = map[id];
    if (e && (!best || e.t > best.t)) best = e;
  }
  return best;
}

function cleanIds(ids: Iterable<string | null | undefined>): string[] {
  const out = new Set<string>();
  for (const id of ids) if (typeof id === "string" && id.trim()) out.add(id.trim());
  return [...out];
}

let cloudProbe: (id: string) => boolean = () => false;

/** The watchlist knows which ids the shared cloud holds; it registers that check here. */
export function setLibraryCloudProbe(probe: (id: string) => boolean): void {
  cloudProbe = probe;
}

/**
 * Record that a profile added or removed a title: the active one, or `of.ownerId`, where the
 * caller has read the cloud itself. No-op unless separation is on.
 */
export function recordLibraryOwnership(
  ids: Iterable<string | null | undefined>,
  on: boolean,
  of?: { ownerId: string; inCloud: boolean },
): void {
  const scope = separateLibraryScope(of?.ownerId);
  if (!scope) return;
  const list = cleanIds(ids);
  if (list.length === 0) return;
  const alreadyInCloud = on && (of ? of.inCloud : list.some((id) => cloudProbe(id)));
  const t = Date.now();
  const holder = scope.holderId;
  // An untagged title in the cloud is the login holder's. Another profile adding it would
  // otherwise read as "theirs" and take it out of the holder's library, so pin it first.
  if (on && alreadyInCloud && holder !== scope.profileId) {
    const group = [scope.profileId, ...scope.sharers];
    const holderMap = readLibOwners(holder);
    if (!entryFor(holderMap, list) && profileOwns(holder, group, holder, list)) {
      const pinned: LibOwnerMap = { ...holderMap };
      for (const id of list) pinned[id] = { on: true, t: t - 1 };
      replaceLibOwners(holder, pinned);
    }
  }
  // A title the cloud didn't hold is this profile's alone. Without a record saying the
  // holder doesn't have it, removing it again would leave it untagged, so the holder's.
  if (on && !alreadyInCloud && holder !== scope.profileId) {
    const holderMap = readLibOwners(holder);
    if (!entryFor(holderMap, list)) {
      const absent: LibOwnerMap = { ...holderMap };
      for (const id of list) absent[id] = { on: false, t: t - 1 };
      replaceLibOwners(holder, absent);
    }
  }
  const next: LibOwnerMap = { ...readLibOwners(scope.profileId) };
  for (const id of list) next[id] = { on, t };
  // The sealed library section reseals from the change notice replaceLibOwners sends.
  replaceLibOwners(scope.profileId, next);
}

/**
 * Whether `profileId` has the title, among the profiles sharing one login. Its own record
 * decides; without one, a title another profile added is theirs, and an untagged title
 * is the login holder's.
 */
function profileOwns(
  profileId: string,
  group: readonly string[],
  holderId: string,
  ids: readonly string[],
): boolean {
  const own = entryFor(readLibOwners(profileId), ids);
  if (own) return own.on;
  if (group.some((p) => p !== profileId && entryFor(readLibOwners(p), ids)?.on)) return false;
  return profileId === holderId;
}

/**
 * Whether a cloud title belongs in the active profile's library. Any of `ids` may name
 * it (tt… on the cloud, tmdb:… or kitsu:… locally). True whenever separation is off.
 */
export function ownsLibraryItem(ids: Iterable<string | null | undefined>): boolean {
  const scope = separateLibraryScope();
  if (!scope) return true;
  const group = [scope.profileId, ...scope.sharers];
  return profileOwns(scope.profileId, group, scope.holderId, cleanIds(ids));
}

/** What the active profile's own record says of a title; null without one, or without separation. */
export function ownLibraryRecord(ids: Iterable<string | null | undefined>): LibOwnerEntry | null {
  const scope = separateLibraryScope();
  return scope ? entryFor(readLibOwners(scope.profileId), cleanIds(ids)) : null;
}

/**
 * Whether a profile other than the active one still has this title. The cloud copy is
 * shared, so removing it from the cloud would take it out of that profile's library too.
 */
export function libraryHeldByOthers(ids: Iterable<string | null | undefined>): boolean {
  const scope = separateLibraryScope();
  if (!scope) return false;
  const list = cleanIds(ids);
  const group = [scope.profileId, ...scope.sharers];
  return scope.sharers.some((p) => profileOwns(p, group, scope.holderId, list));
}

export function subscribeLibOwners(fn: () => void): () => void {
  listeners.add(fn);
  return () => {
    listeners.delete(fn);
  };
}

export function libOwnersVersion(): number {
  return version;
}

/** Re-render when any profile's records change, including after a sync pull. */
export function useLibOwnersVersion(): number {
  return useSyncExternalStore(subscribeLibOwners, libOwnersVersion, libOwnersVersion);
}

if (typeof window !== "undefined") {
  window.addEventListener("storage", (e) => {
    if (e.key && e.key.startsWith(LIB_OWNER_PREFIX)) {
      cache.delete(e.key.slice(LIB_OWNER_PREFIX.length));
      emit();
    }
  });
}
