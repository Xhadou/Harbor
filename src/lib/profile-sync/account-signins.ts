import { activeProfileId } from "@/lib/active-profile-id";
import { readLocalRoster } from "@/lib/profile-sync/roster-store";
import {
  getSecret,
  SECRETS_READY,
  secretsLoaded,
  setSecret,
  subscribeSecretChanges,
} from "@/lib/secret-store";

/**
 * Each profile's sign-ins to other services, and where each comes from: its own, or the
 * primary profile's. A profile that uses its own gets its own recommendations and history
 * (its own Trakt, AniList…); one that uses the primary's shares them. API keys make the same
 * choice (profile-keys.ts).
 *
 * Sign-ins are kept per profile (`<key>.<profileId>`) and travel in that profile's vault,
 * the newest change winning: a Trakt refresh token rotates on use, so the device that
 * refreshed last holds the only one that still works, and a disconnect must not be undone
 * by a device that still had the old connection. Each carries when it last changed (`t`);
 * a disconnect travels as `v: null`. The choices travel the same way.
 *
 * Last.fm stays one connection for the account (its keys are read by name in Rust, which
 * scrobbles music without the page); it travels in the primary's vault.
 *
 * Left out on purpose: Nuvio (its state carries which profile is active on the device), media
 * servers and Plex (addresses on the local network, tied to a device), and the TVDB token (a
 * cache made from the TVDB key).
 */

export const SIGNIN_KEYS: readonly string[] = [
  "harbor.trakt.session.v1",
  "harbor.simkl.session.v1",
  "harbor.mal.session.v1",
  "harbor.anilist.session.v1",
  "harbor.publicmetadb.session.v1",
  "harbor.lastfm.v1.apiKey",
  "harbor.lastfm.v1.apiSecret",
  "harbor.lastfm.v1.sessionKey",
  "harbor.lastfm.v1.username",
  "harbor.sports.api-sports.v1",
  "harbor.iptv.playlists.v1",
];

const KEYS = new Set<string>(SIGNIN_KEYS);

/** One copy for the account, never chosen per profile (see above). */
const ACCOUNT_WIDE = new Set<string>(SIGNIN_KEYS.filter((k) => k.startsWith("harbor.lastfm.v1.")));

/** What a choice is made for: one per service. */
export function signinItem(key: string): string {
  return key;
}

export type SigninEntry = { t: number; v: string | null };
export type Signins = Record<string, SigninEntry>;

// ------------------------------------------------------------ profiles

/** Profiles made from here on start on their own sign-ins and keys; older ones on the primary's. */
export const OWN_BY_DEFAULT_SINCE = Date.UTC(2026, 11, 8);

export function primaryProfileId(): string | null {
  return readLocalRoster().find((p) => p.isPrimary)?.id ?? null;
}

export function profileName(id: string): string {
  return readLocalRoster().find((p) => p.id === id)?.name ?? "";
}

// ------------------------------------------------------------ choices

export type Source = "primary" | "own";
export type SourceEntry = { t: number; v: Source };
type SourceMap = Record<string, Record<string, SourceEntry>>;

const SOURCES_KEY = "harbor.credential-sources.v1";

function readSources(): SourceMap {
  try {
    const parsed = JSON.parse(localStorage.getItem(SOURCES_KEY) ?? "{}") as unknown;
    return parsed && typeof parsed === "object" ? (parsed as SourceMap) : {};
  } catch {
    return {};
  }
}

function writeSources(map: SourceMap): void {
  try {
    localStorage.setItem(SOURCES_KEY, JSON.stringify(map));
  } catch {
    /* the default is worked out again */
  }
}

function putSource(profileId: string, item: string, entry: SourceEntry): void {
  const map = readSources();
  (map[profileId] ??= {})[item] = entry;
  writeSources(map);
}

/** Whether a profile made before choices existed already held `item` of its own (not the primary's). */
type OwnCheck = (profileId: string, item: string, primaryId: string) => boolean;
const ownChecks: OwnCheck[] = [];
const items = new Set<string>(SIGNIN_KEYS.filter((k) => !ACCOUNT_WIDE.has(k)).map(signinItem));

/** Adds things to choose a source for (profile-keys.ts: the API keys) and how to tell a profile had its own. */
export function registerCredentialItems(list: readonly string[], ownCheck: OwnCheck): void {
  for (const i of list) items.add(i);
  ownChecks.push(ownCheck);
}

export function credentialItems(): string[] {
  return [...items];
}

/**
 * Where the profile's `item` comes from. The primary always uses its own. With no choice
 * made, a profile made before choices existed keeps what it had: the primary's, unless it
 * held one of its own; a newer profile starts on its own. That first answer is written down
 * as the oldest possible change, so a choice made anywhere replaces it. A kids profile starts
 * on the primary's API keys, and on sign-ins of its own.
 */
export function sourceOf(profileId: string, item: string): Source {
  const primary = primaryProfileId();
  if (!primary || profileId === primary) return "own";
  const entry = readSources()[profileId]?.[item];
  const profile = readLocalRoster().find((p) => p.id === profileId);
  // A child has no Settings to type a key into, so the first answer is the primary's keys. Later
  // than any first answer (t 1 and 2), so the TV and profiles made before this take it too.
  const chosen = !!entry && entry.t > 2;
  if (profile?.kid && !chosen && !KEYS.has(item) && secretsLoaded()) {
    const v: Source = ownChecks.some((c) => c(profileId, item, primary)) ? "own" : "primary";
    putSource(profileId, item, { t: 3, v });
    return v;
  }
  if (entry && (entry.v === "own" || entry.v === "primary")) return entry.v;
  const createdAt = profile?.createdAt ?? 0;
  const newer = createdAt >= OWN_BY_DEFAULT_SINCE;
  const v: Source = newer || ownChecks.some((c) => c(profileId, item, primary)) ? "own" : "primary";
  // A profile made here knows when it was made (t 2); a device that learnt of it later may not (t 1).
  if (secretsLoaded()) putSource(profileId, item, { t: newer ? 2 : 1, v });
  return v;
}

const sourceListeners = new Set<() => void>();

/** Called whenever a choice changes, here or from another device. Returns a stop. */
export function subscribeSources(fn: () => void): () => void {
  sourceListeners.add(fn);
  return () => sourceListeners.delete(fn);
}

function sourcesChanged(): void {
  for (const fn of sourceListeners) {
    try {
      fn();
    } catch {
      void 0;
    }
  }
  reread();
}

export function setSource(profileId: string, item: string, v: Source): void {
  if (sourceOf(profileId, item) === v) return;
  putSource(profileId, item, { t: Date.now(), v });
  sourcesChanged();
}

/** Every choice of the profile, each with when it was made, for its vault. */
export function sourcesFor(profileId: string): Record<string, SourceEntry> | undefined {
  if (profileId === primaryProfileId()) return undefined;
  for (const item of items) sourceOf(profileId, item);
  const mine = readSources()[profileId];
  return mine && Object.keys(mine).length > 0 ? { ...mine } : undefined;
}

/** Takes every choice made later elsewhere. True when any was. */
export function applySources(profileId: string, incoming: unknown): boolean {
  if (!incoming || typeof incoming !== "object") return false;
  const map = readSources();
  const mine = (map[profileId] ??= {});
  let changed = false;
  for (const [item, e] of Object.entries(incoming as Record<string, unknown>)) {
    const x = e as SourceEntry;
    if (!x || typeof x.t !== "number" || (x.v !== "own" && x.v !== "primary")) continue;
    if ((mine[item]?.t ?? -1) >= x.t) continue;
    mine[item] = { t: x.t, v: x.v };
    changed = true;
  }
  if (!changed) return false;
  writeSources(map);
  sourcesChanged();
  return true;
}

// ------------------------------------------------------------ the copies

function slot(key: string, profileId: string): string {
  return ACCOUNT_WIDE.has(key) ? key : `${key}.${profileId}`;
}

/** The profile whose copy of `key` the active profile uses; null without profiles (one device-wide copy). */
function servingProfile(key: string): string | null {
  const primary = primaryProfileId();
  if (!primary || ACCOUNT_WIDE.has(key)) return null;
  const active = activeProfileId();
  return sourceOf(active, signinItem(key)) === "primary" ? primary : active;
}

/**
 * Builds before profiles chose kept one copy for the device. It becomes the primary's;
 * a profile that had one of its own keeps it.
 */
function adoptDeviceWide(key: string): void {
  const primary = primaryProfileId();
  if (!primary || ACCOUNT_WIDE.has(key) || !secretsLoaded()) return;
  const deviceWide = getSecret(key);
  if (!deviceWide) return;
  if (!getSecret(slot(key, primary))) setSecret(slot(key, primary), deviceWide);
  setSecret(key, null);
}

/** Where the active profile's copy of `key` is stored, for code that reads and writes it itself. */
export function profileSecretKey(key: string): string {
  adoptDeviceWide(key);
  const id = servingProfile(key);
  return id ? slot(key, id) : key;
}

export function readProfileSecret(key: string): string | null {
  return getSecret(profileSecretKey(key));
}

/** Writes where it was read from: a profile using the primary's connection refreshes the primary's. */
export function writeProfileSecret(key: string, value: string | null): void {
  setSecret(profileSecretKey(key), value);
}

/** Whether `profileId` itself holds `key`, not counting the primary's. */
export function holdsOwn(profileId: string, key: string): boolean {
  if (profileId === primaryProfileId()) adoptDeviceWide(key);
  return !!getSecret(slot(key, profileId));
}

registerCredentialItems([], (profileId, item, primary) =>
  SIGNIN_KEYS.some((k) => {
    if (ACCOUNT_WIDE.has(k) || signinItem(k) !== item) return false;
    const own = getSecret(slot(k, profileId));
    return !!own && own !== getSecret(slot(k, primary)) && own !== getSecret(k);
  }),
);

/**
 * Removes the active profile's own copy of a sign-in the app no longer makes, and hands it back.
 * A copy it only borrows from the primary is left. Null before the saved sign-ins are read.
 */
export function takeOwnSecret(key: string): string | null {
  if (!secretsLoaded()) return null;
  adoptDeviceWide(key);
  const at = primaryProfileId() ? slot(key, activeProfileId()) : key;
  const value = getSecret(at);
  if (value) setSecret(at, null);
  return value;
}

/** Moves `from`'s copy of a sign-in to `to`, whose own it replaces (primary-handover.ts). */
export function handOverSignin(key: string, from: string, to: string): void {
  if (ACCOUNT_WIDE.has(key)) return;
  adoptDeviceWide(key);
  const value = getSecret(slot(key, from));
  setSecret(slot(key, to), value);
  if (value != null) setSecret(slot(key, from), null);
}

/** Writes a choice down for a profile that is still the primary, whose own choices don't count yet. */
export function recordSource(profileId: string, item: string, v: Source): void {
  putSource(profileId, item, { t: Date.now(), v });
}

/** After the primary changed: everything that reads a sign-in or key reads it again. */
export function credentialsMoved(): void {
  sourcesChanged();
}

// ------------------------------------------------------------ sync

/** When each copy last changed on this device, and what it was then (as a hash); by stored key. */
const STAMPS_KEY = "harbor.signins.stamps.v1";
type Stamp = { t: number; h: string };

function readStamps(): Record<string, Stamp> {
  try {
    const parsed = JSON.parse(localStorage.getItem(STAMPS_KEY) ?? "{}") as unknown;
    return parsed && typeof parsed === "object" ? (parsed as Record<string, Stamp>) : {};
  } catch {
    return {};
  }
}

function writeStamps(stamps: Record<string, Stamp>): void {
  try {
    localStorage.setItem(STAMPS_KEY, JSON.stringify(stamps));
  } catch {
    /* the next change stamps again */
  }
}

/** FNV-1a: only to tell whether a value changed, never stored next to the value. */
function hash(value: string | null): string {
  if (value == null) return "-";
  let h = 0x811c9dc5;
  for (let i = 0; i < value.length; i++) {
    h ^= value.charCodeAt(i);
    h = Math.imul(h, 0x01000193);
  }
  return (h >>> 0).toString(16);
}

/** Set while another device's sign-ins are written here, so they keep that device's time. */
let applying = false;
/** Set while a connection a service refused is cleared here (expireQuietly). */
let quiet = false;

/**
 * Runs `clear`, a service refusing this device's copy of a connection (a spent refresh token,
 * a 401), without telling the other devices. A refusal here often means another device
 * refreshed first and holds the live token, which then arrives through the vault; only a
 * disconnect someone chose travels. The copy cleared here keeps its old time, so the newer one
 * replaces it.
 */
export function expireQuietly(clear: () => void): void {
  quiet = true;
  try {
    clear();
  } finally {
    quiet = false;
  }
}

/**
 * What the profile itself holds, each with when it changed. A value that differs from its
 * stamp changed without this module seeing it (another window, an older build) and counts as now.
 */
export function buildSignins(profileId: string, now = Date.now()): Signins | undefined {
  const stamps = readStamps();
  let restamped = false;
  const out: Signins = {};
  const primary = profileId === primaryProfileId();
  for (const key of SIGNIN_KEYS) {
    if (ACCOUNT_WIDE.has(key) && !primary) continue;
    if (primary) adoptDeviceWide(key);
    const at = slot(key, profileId);
    const value = getSecret(at) || null;
    const h = hash(value);
    let stamp = stamps[at];
    if (!stamp) {
      // Never held here: nothing to say about it.
      if (value == null) continue;
      stamp = { t: now, h };
    } else if (stamp.h !== h) {
      stamp = { t: now, h };
    }
    if (stamps[at] !== stamp) {
      stamps[at] = stamp;
      restamped = true;
    }
    out[key] = { t: stamp.t, v: value };
  }
  if (restamped) writeStamps(stamps);
  return Object.keys(out).length > 0 ? out : undefined;
}

function isEntry(e: unknown): e is SigninEntry {
  if (!e || typeof e !== "object") return false;
  const x = e as SigninEntry;
  return (
    typeof x.t === "number" && Number.isFinite(x.t) && (x.v === null || typeof x.v === "string")
  );
}

/** The session modules cache what they read; this is the signal they read again on. */
function reread(): void {
  try {
    window.dispatchEvent(new Event(SECRETS_READY));
  } catch {
    /* read on next start */
  }
}

// Switching profile switches whose copies are read.
if (typeof window !== "undefined" && typeof window.addEventListener === "function") {
  window.addEventListener("harbor:active-profile-changed", reread);
}

/** Takes every sign-in of the profile that changed later elsewhere than here. True when any did. */
export function applySignins(profileId: string, incoming: unknown): boolean {
  if (!incoming || typeof incoming !== "object") return false;
  const stamps = readStamps();
  let changed = false;
  for (const [key, entry] of Object.entries(incoming as Record<string, unknown>)) {
    if (!KEYS.has(key) || !isEntry(entry)) continue;
    if (ACCOUNT_WIDE.has(key) && profileId !== primaryProfileId()) continue;
    const at = slot(key, profileId);
    const mine = stamps[at];
    if (mine && mine.t >= entry.t) continue;
    applying = true;
    try {
      setSecret(at, entry.v);
    } finally {
      applying = false;
    }
    stamps[at] = { t: entry.t, h: hash(entry.v) };
    changed = true;
  }
  if (!changed) return false;
  writeStamps(stamps);
  reread();
  return true;
}

/** The sign-in a stored copy is of, or null for anything else (a device-wide copy, another key). */
function slotOf(storedKey: string): string | null {
  if (ACCOUNT_WIDE.has(storedKey)) return storedKey;
  for (const key of SIGNIN_KEYS) {
    if (!ACCOUNT_WIDE.has(key) && storedKey.startsWith(`${key}.`)) return key;
  }
  return null;
}

/**
 * Stamps a copy the moment it changes here and calls `onChange` (a vault reseal), and the
 * same when a choice changes. Returns a stop.
 */
export function startSigninTriggers(onChange: () => void): () => void {
  const stopSecrets = subscribeSecretChanges((storedKey, value) => {
    if (applying || !slotOf(storedKey)) return;
    const stamps = readStamps();
    if (quiet) {
      // Known here, so not restamped as new by the next build; the time stays the old one.
      stamps[storedKey] = { t: stamps[storedKey]?.t ?? 0, h: hash(value) };
      writeStamps(stamps);
      return;
    }
    stamps[storedKey] = { t: Date.now(), h: hash(value) };
    writeStamps(stamps);
    onChange();
  });
  const stopSources = subscribeSources(onChange);
  return () => {
    stopSecrets();
    stopSources();
  };
}
