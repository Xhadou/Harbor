// Concrete modules, never the @/lib/profile-sync barrel (see sections.ts).
// The Continue Watching and watched stores are NOT imported here: they reach the settings
// module, which imports this layer's sections, and that would close a cycle. They are told
// by window event that storage changed, and private-triggers.ts watches them for changes.
import { withoutStremioLogin } from "@/lib/cw-profile";
import {
  mergeLibOwners,
  normalizeLibOwners,
  readLibOwners,
  replaceLibOwners,
} from "@/lib/profile-library";
import { localIdFor, syncIdFor } from "@/lib/profile-sync/id-map";
import {
  mergeKeyed,
  normalizeKeyedDoc,
  normalizeShadow,
  pruneGone,
  trackStore,
  trimKeyedPayload,
  type Combine,
  type KeyedDoc,
  type KeyedEntry,
  type Shadow,
  type Stamp,
} from "@/lib/profile-sync/keyed-merge";
import { readLocalRoster } from "@/lib/profile-sync/roster-store";
import { markSectionCleared } from "@/lib/profile-sync/scheduler";
import { makeSealedSection } from "@/lib/profile-sync/sealed-section";
import { isStructurallyEmpty } from "@/lib/profile-sync/sections";
import type { SectionAdapter, SectionKey } from "@/lib/profile-sync/types";
import { usableVaultKey } from "@/lib/profile-sync/vault-keys";
import {
  mergeWatchedBy,
  normalizeWatchedBy,
  type WatchedByMap,
} from "@/lib/profile-sync/watched-by-merge";
import { primaryLoginHolder } from "@/lib/shared-login";
import { setItemWithRecovery } from "@/lib/storage-recovery";
import { readWatchedByMap, replaceWatchedByMap } from "@/lib/watched-by";
import {
  addonTimes,
  fillFrom,
  isAddon,
  isTitle,
  keepsAddons,
  keepsTitles,
  localAddons,
  localTitles,
  saveAddons,
  saveTitles,
} from "./signed-out-stores";

/**
 * What makes a profile's page its own, for profiles that share one Stremio login: which
 * titles it put in the library, what it is part-way through, what it has watched. Stremio
 * has one library per account, so none of this can live there; it travels over the Harbor
 * sign-in instead, sealed with the account's vault key, because it is a household's viewing
 * history and the sync server is not the user's.
 *
 * A profile with no Stremio login has no other place at all, so its watchlist and its
 * add-ons travel here too (signed-out-stores.ts).
 *
 * Each store is merged per key with removals carried (keyed-merge.ts): two devices of one
 * profile both add, and neither's copy is ever replaced whole. What travels is limited by
 * the sealed size only (sealed-section.ts): the oldest entries stay behind when a profile's
 * history outgrows the section, and Settings says so. An entry left behind that way is not
 * removed anywhere, so it leaves no removal record either.
 */
type Store = {
  name: string;
  /** A set stores keys only; a map stores a value per key. */
  kind: "set" | "map";
  /** Null when the store is not there at all, as after a sign-out (see trackStore). */
  read: (profileId: string) => Record<string, unknown> | null;
  write: (
    profileId: string,
    next: Record<string, unknown>,
    times: Record<string, number>,
  ) => boolean;
  /** The entry's own time, where entries carry one. */
  stamp?: Stamp;
  /**
   * Set for a list something else keeps while the profile has a Stremio login. Then this
   * device neither sends nor applies it: what another device sealed is handed on as it came.
   */
  signedOut?: {
    keeps: (profileId: string) => boolean;
    /** Each entry's own time, where the entry as it travels does not say. */
    times?: (profileId: string) => Record<string, number>;
    valid: (key: string, value: unknown) => boolean;
    combine: Combine;
  };
  /** Runs after a merge changed the store, with what it now holds. */
  afterWrite?: (profileId: string, next: Record<string, unknown>) => void;
};

const SHADOW_PREFIX = "harbor.sync.shadow.";

function rawStore(
  name: string,
  prefix: string,
  kind: Store["kind"],
  stamp?: Stamp,
  afterWrite?: Store["afterWrite"],
): Store {
  return {
    name,
    kind,
    stamp,
    afterWrite,
    read: (profileId) => {
      try {
        const stored = localStorage.getItem(prefix + profileId);
        if (stored == null) return null;
        const raw = JSON.parse(stored) as unknown;
        if (kind === "set") {
          // Not a list is not an emptied store: only a present list can record removals.
          if (!Array.isArray(raw)) return null;
          const out: Record<string, unknown> = {};
          for (const k of raw) if (typeof k === "string" && k) out[k] = true;
          return out;
        }
        return raw && typeof raw === "object" && !Array.isArray(raw)
          ? { ...(raw as Record<string, unknown>) }
          : null;
      } catch {
        return null;
      }
    },
    write: (profileId, next) =>
      setItemWithRecovery(
        prefix + profileId,
        JSON.stringify(kind === "set" ? Object.keys(next) : next),
      ),
  };
}

const timeOf: Stamp = (v) => {
  if (typeof v === "number") return v;
  const t = (v as { t?: unknown } | null)?.t;
  return typeof t === "number" ? t : undefined;
};

const LIBRARY: Store[] = [
  {
    name: "owners",
    kind: "map",
    stamp: timeOf,
    // Tags are switched off rather than deleted, so an empty map is only ever "not there".
    read: (profileId) => {
      const owners = readLibOwners(profileId);
      return Object.keys(owners).length > 0 ? { ...owners } : null;
    },
    write: (profileId, next) => replaceLibOwners(profileId, normalizeLibOwners(next)),
  },
  {
    name: "titles",
    kind: "map",
    stamp: (v) => (v as { addedAt?: number }).addedAt,
    signedOut: { keeps: keepsTitles, valid: isTitle, combine: fillFrom },
    read: localTitles,
    write: saveTitles,
    afterWrite: () => emitWindow(PRIVATE_LIBRARY_SYNCED),
  },
  {
    name: "addons",
    kind: "map",
    signedOut: { keeps: keepsAddons, times: addonTimes, valid: isAddon, combine: fillFrom },
    read: localAddons,
    write: saveAddons,
    afterWrite: () => {
      emitWindow(PRIVATE_LIBRARY_SYNCED);
      emitWindow("harbor:addons-changed");
    },
  },
];

const WATCHING: Store[] = [
  rawStore("cw", "harbor.localcw.private.v1.", "map", timeOf),
  rawStore("resume", "harbor.resume.private.v1.", "map", timeOf),
  rawStore("dismissed", "harbor.cw.dismissed.private.v1.", "map", timeOf),
];

// When each film was marked sits beside the set (movie-watched.ts) and is not synced itself, so
// a film another device removed would leave its time behind to be read against a later mark.
// The watched flags travel as a store of their own, with their own removal records.
const MOVIE_TIMES_PREFIX = "harbor.moviewatched.at.v1.";

function dropRemovedMovieTimes(profileId: string, next: Record<string, unknown>): void {
  try {
    const raw = localStorage.getItem(MOVIE_TIMES_PREFIX + profileId);
    if (raw == null) return;
    const times = JSON.parse(raw) as unknown;
    if (!times || typeof times !== "object" || Array.isArray(times)) return;
    const kept: Record<string, unknown> = {};
    for (const [id, at] of Object.entries(times)) {
      if (id in next || `movie:${id}` in next || `tmdb:${id}` in next) kept[id] = at;
    }
    if (Object.keys(kept).length === Object.keys(times).length) return;
    if (Object.keys(kept).length === 0) localStorage.removeItem(MOVIE_TIMES_PREFIX + profileId);
    else setItemWithRecovery(MOVIE_TIMES_PREFIX + profileId, JSON.stringify(kept));
  } catch {
    // A times store that cannot be read has nothing to drop.
  }
}

const WATCHED: Store[] = [
  rawStore("flags", "harbor.watchedFlag.v1.", "set"),
  rawStore("movies", "harbor.moviewatched.v1.", "set", undefined, dropRemovedMovieTimes),
  rawStore("episodes", "harbor.manualwatched.v1.", "set"),
  rawStore("unwatched", "harbor.manualunwatched.v1.", "set"),
  rawStore("meta", "harbor.manualwatched.meta.v1.", "map"),
  rawStore("watchedAt", "harbor.manualwatched.at.v1.", "map", timeOf),
  rawStore("unwatchedAt", "harbor.manualunwatched.at.v1.", "map", timeOf),
];

function readShadow(store: Store, profileId: string): Shadow {
  try {
    return normalizeShadow(
      JSON.parse(localStorage.getItem(`${SHADOW_PREFIX}${store.name}.${profileId}`) ?? "null"),
    );
  } catch {
    return normalizeShadow(null);
  }
}

function writeShadow(store: Store, profileId: string, before: Shadow, next: Shadow): void {
  const encoded = JSON.stringify(next);
  if (encoded === JSON.stringify(before)) return;
  setItemWithRecovery(`${SHADOW_PREFIX}${store.name}.${profileId}`, encoded);
}

const inUse = (store: Store, profileId: string): boolean =>
  !store.signedOut || store.signedOut.keeps(profileId);

/**
 * An entry of a signed-out list keeps the time it was agreed at when that is later than its
 * own (an add-on moved elsewhere has no time of its own here). One that is here although it
 * was recorded as gone was put back, or kept while a Stremio login held the list: it is newer.
 */
function stampFor(store: Store, profileId: string, shadow: Shadow): Stamp | undefined {
  if (!store.signedOut) return store.stamp;
  const times = store.signedOut.times?.(profileId);
  return (value, key) => {
    const at = Math.max(times?.[key] ?? store.stamp?.(value, key) ?? 0, shadow.seen[key] ?? 0);
    const gone = shadow.gone[key];
    return gone !== undefined && gone >= at ? gone + 1 : at;
  };
}

/** `doc` with what `before` holds and this device neither has nor removed. */
function handOn(doc: KeyedDoc, before: KeyedDoc, now: number): KeyedDoc {
  const items = { ...doc.items };
  const gone = { ...doc.gone };
  for (const [key, at] of Object.entries(before.gone)) {
    if (items[key] && items[key].t > at) continue;
    gone[key] = Math.max(gone[key] ?? 0, at);
  }
  for (const [key, entry] of Object.entries(before.items)) {
    if (!(key in items) && !(gone[key] >= entry.t)) items[key] = entry;
  }
  return { items, gone: pruneGone(gone, now) };
}

const storeDoc = (payload: unknown, store: Store): KeyedDoc =>
  normalizeKeyedDoc((payload as Record<string, unknown> | null | undefined)?.[store.name]);

/**
 * `before` is the document this one replaces. Given it, what is in there and not here is kept
 * in: with no Stremio login the document can be the only copy a device has, the TV's always.
 */
export function buildPrivatePayload(
  stores: Store[],
  profileId: string,
  before?: unknown,
): Record<string, KeyedDoc> {
  const out: Record<string, KeyedDoc> = {};
  const now = Date.now();
  const handsOn = withoutStremioLogin(profileId);
  for (const store of stores) {
    const shadow = readShadow(store, profileId);
    const tracked = trackStore(
      inUse(store, profileId) ? store.read(profileId) : null,
      shadow,
      now,
      stampFor(store, profileId, shadow),
      store.kind === "map",
    );
    writeShadow(store, profileId, shadow, tracked.shadow);
    const doc =
      before && (handsOn || store.signedOut)
        ? handOn(tracked.doc, storeDoc(before, store), now)
        : tracked.doc;
    if (!isStructurallyEmpty(doc)) out[store.name] = doc;
  }
  return out;
}

/** True when something on this device changed. */
export function applyPrivatePayload(stores: Store[], profileId: string, payload: unknown): boolean {
  if (!payload || typeof payload !== "object") return false;
  const now = Date.now();
  let touched = false;
  for (const store of stores) {
    if (!inUse(store, profileId)) continue;
    const incoming = storeDoc(payload, store);
    // A map entry that arrives without its value has nothing to store.
    if (store.kind === "map") {
      for (const [key, entry] of Object.entries(incoming.items)) {
        if (entry.v == null || store.signedOut?.valid(key, entry.v) === false) {
          delete incoming.items[key];
        }
      }
    }
    if (isStructurallyEmpty(incoming)) continue;
    const shadow = readShadow(store, profileId);
    const merged = mergeKeyed(
      store.read(profileId),
      shadow,
      incoming,
      now,
      stampFor(store, profileId, shadow),
      store.signedOut?.combine,
    );
    if (merged.changed && !store.write(profileId, merged.next, merged.shadow.seen)) continue;
    if (merged.changed) store.afterWrite?.(profileId, merged.next);
    writeShadow(store, profileId, shadow, merged.shadow);
    touched = touched || merged.changed;
  }
  return touched;
}

/**
 * Takes in what arrived for a signed-out list while the profile still looked signed in, as
 * when its document comes before the profile's own record. Nothing removed here comes back.
 */
function takeMissed(profileId: string, before: unknown): void {
  for (const store of LIBRARY) {
    if (!store.signedOut?.keeps(profileId)) continue;
    const shadow = readShadow(store, profileId);
    const local = store.read(profileId) ?? {};
    const missed = Object.entries(storeDoc(before, store).items).filter(
      ([key]) => !(key in local) && shadow.seen[key] === undefined,
    );
    if (missed.length === 0) continue;
    applyPrivatePayload([store], profileId, {
      [store.name]: { items: Object.fromEntries(missed), gone: {} },
    });
  }
}

/** Oldest entries first, across the payload's stores (keyed-merge.ts). */
const fitKeyed = (plain: unknown, budget: number, sizeOf: (plain: unknown) => Promise<number>) =>
  trimKeyedPayload(plain as Record<string, KeyedDoc>, budget, sizeOf);

function holdsPrimaryLogin(profileId: string): boolean {
  return primaryLoginHolder(readLocalRoster()) === profileId;
}

/** Another device's Continue Watching was merged into storage; the stores re-read it. */
export const PRIVATE_WATCHING_SYNCED = "harbor:profile-watching-synced";

/** The watchlist or the add-ons of a profile without a Stremio login came in, or changed. */
export const PRIVATE_LIBRARY_SYNCED = "harbor:profile-library-synced";

function emitWindow(name: string): void {
  if (typeof window !== "undefined") window.dispatchEvent(new CustomEvent(name));
}

const library = makeSealedSection({
  section: "sealed.library",
  compress: true,
  fit: fitKeyed,
  readPlain: (profileId, before) => {
    if (before) takeMissed(profileId, before);
    return buildPrivatePayload(LIBRARY, profileId, before);
  },
  applyPlain: (profileId, payload) => {
    applyPrivatePayload(LIBRARY, profileId, payload);
    // Not this device's to show: signin-carry.ts puts them in the Stremio account.
    if (!withoutStremioLogin(profileId) && listsAnything(payload)) {
      emitWindow(PRIVATE_LIBRARY_SYNCED);
    }
  },
});

const SIGNED_OUT = LIBRARY.filter((store) => store.signedOut);

const listsAnything = (payload: unknown): boolean =>
  SIGNED_OUT.some((store) => Object.keys(storeDoc(payload, store).items).length > 0);

export type SignedOutList = "titles" | "addons";

/** What the account still lists as kept without a Stremio login for this profile. */
export async function sealedSignedOutLists(
  profileId: string,
): Promise<Record<SignedOutList, Record<string, KeyedEntry>>> {
  const doc = await library.peek(profileId);
  const out: Record<string, Record<string, KeyedEntry>> = {};
  for (const store of SIGNED_OUT) {
    const items = Object.entries(storeDoc(doc, store).items);
    const gone = readShadow(store, profileId).gone;
    out[store.name] = Object.fromEntries(
      items.filter(([key, e]) => store.signedOut!.valid(key, e.v) && !(gone[key] >= e.t)),
    );
  }
  return out;
}

/** When this device took `key` off the profile's list; -1 if it did not. */
export function goneFromList(list: SignedOutList, profileId: string, key: string): number {
  const store = SIGNED_OUT.find((s) => s.name === list)!;
  return readShadow(store, profileId).gone[key] ?? -1;
}

/** These are in the Stremio account now, so the profile's own list lets go of them. */
export function letGoOf(list: SignedOutList, profileId: string, entries: Map<string, number>) {
  if (entries.size === 0) return;
  const store = SIGNED_OUT.find((s) => s.name === list)!;
  const shadow = readShadow(store, profileId);
  const gone = { ...shadow.gone };
  for (const [key, t] of entries) gone[key] = Math.max(gone[key] ?? 0, t, Date.now());
  writeShadow(store, profileId, shadow, { ...shadow, gone });
  library.schedule(profileId);
}

const watching = makeSealedSection({
  section: "sealed.watching",
  compress: true,
  fit: fitKeyed,
  readPlain: (profileId, before) => buildPrivatePayload(WATCHING, profileId, before),
  applyPlain: (profileId, payload) => {
    if (!applyPrivatePayload(WATCHING, profileId, payload)) return;
    emitWindow(PRIVATE_WATCHING_SYNCED);
    emitWindow("harbor:continue-watching-updated");
  },
});

/**
 * The watched marks of the profile holding the household's Stremio login (the primary,
 * unless the role was handed on) are the account's own and are reconciled with the cloud;
 * sending them this way as well would let one path undo the other. Without a login there is
 * no cloud to hold them, and they travel like any other profile's.
 */
const marksAreTheAccounts = (profileId: string): boolean =>
  holdsPrimaryLogin(profileId) && !withoutStremioLogin(profileId);

const watched = makeSealedSection({
  section: "sealed.watched",
  compress: true,
  fit: fitKeyed,
  readPlain: (profileId, before) =>
    marksAreTheAccounts(profileId) ? null : buildPrivatePayload(WATCHED, profileId, before),
  applyPlain: (profileId, payload) => {
    if (marksAreTheAccounts(profileId)) return;
    if (applyPrivatePayload(WATCHED, profileId, payload)) emitWindow("harbor:watched-changed");
  },
});

/** Who watched what. Profile ids differ per device, so they cross as syncIds. */
const watchedBy = makeSealedSection({
  section: "sealed.watchedby",
  account: true,
  compress: true,
  // Trimmed as one keyed store, each record its own entry, then unwrapped again.
  fit: async (plain, budget, sizeOf) => {
    const unwrap = (doc: Record<string, KeyedDoc>): WatchedByMap => {
      const out: WatchedByMap = {};
      for (const [mediaId, entry] of Object.entries(doc.w.items)) {
        out[mediaId] = entry.v as WatchedByMap[string];
      }
      return out;
    };
    const items: KeyedDoc["items"] = {};
    for (const [mediaId, entry] of Object.entries(plain as WatchedByMap)) {
      items[mediaId] = { t: entry.t, v: entry };
    }
    const fit = await trimKeyedPayload({ w: { items, gone: {} } }, budget, (doc) =>
      sizeOf(unwrap(doc)),
    );
    return fit && { payload: unwrap(fit.payload), dropped: fit.dropped };
  },
  readPlain: () => {
    const out: WatchedByMap = {};
    for (const [mediaId, entry] of Object.entries(readWatchedByMap())) {
      const syncId = syncIdFor(entry.p);
      if (syncId) out[mediaId] = { p: syncId, t: entry.t };
    }
    return out;
  },
  applyPlain: (_profileId, payload) => {
    const incoming: WatchedByMap = {};
    for (const [mediaId, entry] of Object.entries(normalizeWatchedBy(payload))) {
      const localId = localIdFor(entry.p);
      if (localId) incoming[mediaId] = { p: localId, t: entry.t };
    }
    const before = readWatchedByMap();
    const merged = mergeWatchedBy(before, incoming);
    if (JSON.stringify(merged) !== JSON.stringify(before)) replaceWatchedByMap(merged);
  },
});

/**
 * The same data as it travelled before it was sealed. Nothing is sent this way any more;
 * what another device or an older build left there is taken in once, and then removed from
 * the server by a device that can keep it sealed instead.
 */
function retirePlain(section: SectionKey, profileId?: string): void {
  void usableVaultKey().then((key) => {
    if (key) markSectionCleared(section, profileId);
  });
}

const plainLibrarySection: SectionAdapter = {
  read: () => null,
  write: (profileId, value) => {
    const incoming = normalizeLibOwners(value);
    if (Object.keys(incoming).length === 0) return true;
    replaceLibOwners(profileId, mergeLibOwners(readLibOwners(profileId), incoming));
    library.schedule(profileId);
    retirePlain("library", profileId);
    return true;
  },
};

const plainWatchedBySection: SectionAdapter = {
  read: () => null,
  write: (_profileId, value) => {
    const incoming = normalizeWatchedBy(value);
    if (Object.keys(incoming).length === 0) return true;
    replaceWatchedByMap(mergeWatchedBy(readWatchedByMap(), incoming));
    watchedBy.schedule();
    retirePlain("watchedby");
    return true;
  },
};

export const privateSections: Record<string, SectionAdapter> = {
  "sealed.library": library.adapter,
  "sealed.watching": watching.adapter,
  "sealed.watched": watched.adapter,
  "sealed.watchedby": watchedBy.adapter,
  library: plainLibrarySection,
  watchedby: plainWatchedBySection,
};

/** Reseal after a store changed; see private-triggers.ts. `profileId` omitted: every profile. */
export const privateSchedulers = {
  library: library.schedule,
  watching: watching.schedule,
  watched: watched.schedule,
  watchedBy: watchedBy.schedule,
};
