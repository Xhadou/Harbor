import {
  getSecret,
  readSharedSecret,
  SECRETS_READY,
  setSecret,
  subscribeSecretChanges,
  writeSharedSecret,
} from "@/lib/secret-store";

/**
 * The account's sign-ins to other services, carried in the vault so a connection made on
 * one device serves every device and every profile: connect Trakt on a Mac and the TV
 * scrobbles to it; disconnect anywhere and it is gone everywhere.
 *
 * Unlike the vault's Stremio session and keys (filled in where missing, never replaced),
 * the newest change wins: a Trakt refresh token rotates on use, so the device that refreshed
 * last holds the only one that still works, and a disconnect must not be undone by a device
 * that still had the old connection. Each key carries when it last changed (`t`); a
 * disconnect travels as `v: null`.
 *
 * Left out on purpose: Nuvio (its state carries which profile is active on the device), media
 * servers and Plex (addresses on the local network, tied to a device), and the TVDB token (a
 * cache made from the TVDB key, which travels with the settings).
 */

/** Sessions kept under one shared key (secret-store readSharedSecret). */
const SHARED_SESSIONS = [
  "harbor.trakt.session.v1",
  "harbor.simkl.session.v1",
  "harbor.mal.session.v1",
  "harbor.anilist.session.v1",
  "harbor.publicmetadb.session.v1",
] as const;

export const SIGNIN_KEYS: readonly string[] = [
  ...SHARED_SESSIONS,
  "harbor.letterboxd.session.v1",
  "harbor.lastfm.v1.apiKey",
  "harbor.lastfm.v1.apiSecret",
  "harbor.lastfm.v1.sessionKey",
  "harbor.lastfm.v1.username",
  "harbor.sports.api-sports.v1",
  "harbor.iptv.playlists.v1",
];

const SHARED = new Set<string>(SHARED_SESSIONS);
const KEYS = new Set<string>(SIGNIN_KEYS);

export type SigninEntry = { t: number; v: string | null };
export type Signins = Record<string, SigninEntry>;

/** When each sign-in last changed on this device, and what it was then (as a hash). */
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

function readValue(key: string): string | null {
  return SHARED.has(key) ? readSharedSecret(key) : getSecret(key);
}

function writeValue(key: string, value: string | null): void {
  if (SHARED.has(key)) writeSharedSecret(key, value);
  else setSecret(key, value);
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
 * What this device holds, each with when it changed. A value that differs from its stamp
 * changed without this module seeing it (another window, an older build) and counts as now.
 */
export function buildSignins(now = Date.now()): Signins | undefined {
  const stamps = readStamps();
  let restamped = false;
  const out: Signins = {};
  for (const key of SIGNIN_KEYS) {
    const value = readValue(key) || null;
    const h = hash(value);
    let stamp = stamps[key];
    if (!stamp) {
      // Never held here: nothing to say about it.
      if (value == null) continue;
      stamp = { t: now, h };
    } else if (stamp.h !== h) {
      stamp = { t: now, h };
    }
    if (stamps[key] !== stamp) {
      stamps[key] = stamp;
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

/** Takes every sign-in that changed later elsewhere than here. True when any did. */
export function applySignins(incoming: unknown): boolean {
  if (!incoming || typeof incoming !== "object") return false;
  const stamps = readStamps();
  let changed = false;
  for (const [key, entry] of Object.entries(incoming as Record<string, unknown>)) {
    if (!KEYS.has(key) || !isEntry(entry)) continue;
    const mine = stamps[key];
    if (mine && mine.t >= entry.t) continue;
    applying = true;
    try {
      writeValue(key, entry.v);
    } finally {
      applying = false;
    }
    stamps[key] = { t: entry.t, h: hash(entry.v) };
    changed = true;
  }
  if (!changed) return false;
  writeStamps(stamps);
  // The session modules cache what they read; this is the signal they re-read on.
  try {
    window.dispatchEvent(new Event(SECRETS_READY));
  } catch {
    /* read on next start */
  }
  return true;
}

/**
 * Stamps a sign-in the moment it changes here and calls `onChange` (a vault reseal). Returns
 * a stop.
 */
export function startSigninTriggers(onChange: () => void): () => void {
  return subscribeSecretChanges((key, value) => {
    if (applying || !KEYS.has(key)) return;
    const stamps = readStamps();
    if (quiet) {
      // Known here, so not restamped as new by the next build; the time stays the old one.
      stamps[key] = { t: stamps[key]?.t ?? 0, h: hash(value) };
      writeStamps(stamps);
      return;
    }
    // A per-profile copy an older build kept is adopted under the shared key: that one counts.
    stamps[key] = { t: Date.now(), h: hash(value) };
    writeStamps(stamps);
    onChange();
  });
}
