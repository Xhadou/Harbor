import { version as osVersion } from "@tauri-apps/plugin-os";
import { APP_VERSION } from "@/lib/build-info";
import { isAndroidTv, osClass } from "@/lib/platform";
import { getSecret, setSecret } from "@/lib/secret-store";
import { setItemWithRecovery } from "@/lib/storage-recovery";
import { currentAuthor, logoutAuthor } from "@/lib/theme-auth";
import { readJson } from "./keys";
import { forgetVaultKey } from "./vault-crypto";
import { HARBOR_VAULT_SYNC_BASE } from "@/lib/config/endpoints";
import { flushSyncNow, markSectionDirty } from "./scheduler";
import { revOf } from "./revs";
import { docKey } from "./sections";
import { ACCOUNT_SCOPE } from "./types";
import type { SectionAdapter } from "./types";

/**
 * Active sessions, as Telegram shows them: every device signed in to this Harbor account,
 * and a way to sign other devices out.
 *
 * Upstream's server has no sessions API (only a device's own logout), so signing a device
 * out is cooperative: a session marked ended in the account's `devices` section signs
 * itself out of Harbor, and forgets the vault key, at its next sync. A device that never
 * syncs again keeps its token until it expires; what it holds is unchanged by this.
 *
 * Only an older session may end a newer one. "Older" is not the sign-in time a session
 * claims for itself, which a modified client could backdate, but the order in which this
 * device first saw sessions appear on the account: everything already there at its first
 * sync came before it, everything that turns up later came after. Each device applies that
 * rule to requests that would end itself, so a newer session cannot end an older one even
 * if it writes the request.
 */

const SESSION_PREFIX = "harbor.session.v1."; // this device's session, per account
/** The same session, for both Mac editions: one Mac is one device, whichever of them is open. */
const EDITIONS_PREFIX = "harbor.device-session.v1.";
/** There once the Swift edition has been on this Mac (SharedSession.swift). */
const SWIFT_WAS_HERE = "harbor.account.erased.swift";
const DOC_LOCAL = "harbor.sync.devices";
const ORDER_PREFIX = "harbor.sync.session-order.";
const HEARTBEAT_MS = 10 * 60_000;
/** Clock skew tolerated before a time on the account is treated as made up. */
const SKEW_MS = 5 * 60_000;
const TOMBSTONE_MS = 30 * 24 * 3600_000;
export const AUTO_END_DAYS_DEFAULT = 180;
export const AUTO_END_CHOICES = [7, 30, 90, 180, 365] as const;

export type SessionEntry = {
  id: string;
  name: string;
  app: string;
  os: string;
  signedInAt: number;
  lastSeen: number;
  updatedAt: number;
  endedBy?: string | null;
  endedAt?: number | null;
  endReason?: "signed-out" | "inactive" | null;
  /** Set by a session that refused an end request it was not allowed to receive. */
  endRefusedAt?: number | null;
};

export type DevicesDoc = {
  sessions: Record<string, SessionEntry>;
  autoEndDays?: number;
  autoEndUpdatedAt?: number;
};

/** `lastActive` is kept here, not only on the account: a device judges its own idleness. */
type OwnSession = { id: string; signedInAt: number; name?: string; lastActive?: number };
type Order = { seen: Record<string, number>; next: number };

// ---------------------------------------------------------------- storage

function accountId(): string | null {
  return currentAuthor()?.id ?? null;
}

function readOwn(account: string): OwnSession | null {
  const stored = readJson<OwnSession | null>(SESSION_PREFIX + account, null);
  const own = stored && typeof stored.id === "string" ? stored : null;
  const both = readForEditions(account);
  return both && both.id !== own?.id ? { ...own, ...both } : own;
}

function readForEditions(account: string): Pick<OwnSession, "id" | "signedInAt"> | null {
  try {
    const both = JSON.parse(getSecret(EDITIONS_PREFIX + account) ?? "null") as OwnSession | null;
    return both && typeof both.id === "string" && typeof both.signedInAt === "number"
      ? { id: both.id, signedInAt: both.signedInAt }
      : null;
  } catch {
    return null;
  }
}

function writeOwn(account: string, own: OwnSession | null): void {
  if (own) setItemWithRecovery(SESSION_PREFIX + account, JSON.stringify(own));
  else localStorage.removeItem(SESSION_PREFIX + account);
  if (!own) setSecret(EDITIONS_PREFIX + account, null);
  else if (getSecret(SWIFT_WAS_HERE) != null && readForEditions(account)?.id !== own.id)
    setSecret(
      EDITIONS_PREFIX + account,
      JSON.stringify({ id: own.id, signedInAt: own.signedInAt }),
    );
}

function readOrder(account: string): Order {
  const o = readJson<Order | null>(ORDER_PREFIX + account, null);
  return o && o.seen && typeof o.next === "number" ? o : { seen: {}, next: 0 };
}

function writeOrder(account: string, order: Order): void {
  setItemWithRecovery(ORDER_PREFIX + account, JSON.stringify(order));
}

export function normalizeDevices(raw: unknown): DevicesDoc {
  const d = (raw && typeof raw === "object" ? raw : {}) as Partial<DevicesDoc>;
  const sessions: Record<string, SessionEntry> = {};
  const now = Date.now();
  for (const [id, e] of Object.entries(d.sessions ?? {})) {
    if (!e || typeof e !== "object" || e.id !== id) continue;
    if (typeof e.updatedAt !== "number" || typeof e.lastSeen !== "number") continue;
    // An ended session is shown for a while, then dropped.
    if (e.endedAt && now - e.endedAt > TOMBSTONE_MS) continue;
    sessions[id] = {
      id,
      name: typeof e.name === "string" ? e.name.slice(0, 60) : "",
      app: typeof e.app === "string" ? e.app.slice(0, 60) : "",
      os: typeof e.os === "string" ? e.os.slice(0, 60) : "",
      signedInAt: typeof e.signedInAt === "number" ? e.signedInAt : e.lastSeen,
      lastSeen: e.lastSeen,
      updatedAt: e.updatedAt,
      endedBy: typeof e.endedBy === "string" ? e.endedBy : null,
      endedAt: typeof e.endedAt === "number" ? e.endedAt : null,
      endReason: e.endReason === "inactive" || e.endReason === "signed-out" ? e.endReason : null,
      endRefusedAt: typeof e.endRefusedAt === "number" ? e.endRefusedAt : null,
    };
  }
  const autoEndDays = (AUTO_END_CHOICES as readonly number[]).includes(d.autoEndDays as number)
    ? (d.autoEndDays as number)
    : undefined;
  return {
    sessions,
    ...(autoEndDays && { autoEndDays }),
    ...(typeof d.autoEndUpdatedAt === "number" && { autoEndUpdatedAt: d.autoEndUpdatedAt }),
  };
}

function readDoc(): DevicesDoc {
  return normalizeDevices(readJson<unknown>(DOC_LOCAL, null));
}

const listeners = new Set<() => void>();
function emit(): void {
  for (const fn of listeners) fn();
}

function writeDoc(doc: DevicesDoc): void {
  setItemWithRecovery(DOC_LOCAL, JSON.stringify(doc));
  emit();
}

export function subscribeSessions(fn: () => void): () => void {
  listeners.add(fn);
  return () => {
    listeners.delete(fn);
  };
}

// ---------------------------------------------------------------- order

/**
 * Records when sessions first appear in what the SERVER sent, never in this device's own
 * copy: its own session only gets a place once it comes back from the server, after
 * everything that was already there. Sessions first seen in the same doc share a place,
 * and neither may end the other.
 */
export function observeServerDoc(serverDoc: unknown): void {
  const account = accountId();
  if (!account) return;
  const doc = normalizeDevices(serverDoc);
  const order = readOrder(account);
  const fresh = Object.keys(doc.sessions).filter((id) => !(id in order.seen));
  if (!fresh.length) return;
  for (const id of fresh) order.seen[id] = order.next;
  order.next += 1;
  writeOrder(account, order);
}

function isOlder(order: Order, older: string, newer: string): boolean {
  const a = order.seen[older];
  const b = order.seen[newer];
  return typeof a === "number" && typeof b === "number" && a < b;
}

// ---------------------------------------------------------------- this device

function describeDevice(): { name: string; os: string } {
  const os = osClass();
  let ver = "";
  try {
    ver = osVersion();
  } catch {
    /* not in the app */
  }
  const label =
    os === "macos"
      ? ["Mac", "macOS"]
      : os === "windows"
        ? ["Windows PC", "Windows"]
        : os === "linux"
          ? ["Linux PC", "Linux"]
          : os === "android"
            ? [isAndroidTv() ? "Android TV" : "Android", "Android"]
            : ["Browser", "Web"];
  return { name: label[0], os: ver ? `${label[1]} ${ver}` : label[1] };
}

/** Registers this device's session and keeps its last-seen time current. */
export function touchOwnSession(force = false): void {
  const account = accountId();
  if (!account) return;
  let own = readOwn(account);
  const now = Date.now();
  if (!own) own = { id: crypto.randomUUID(), signedInAt: now };
  own = { ...own, lastActive: now };
  writeOwn(account, own);
  const doc = readDoc();
  const current = doc.sessions[own.id];
  if (current?.endedBy) return; // handled by settleEnds
  const device = describeDevice();
  const entry: SessionEntry = {
    id: own.id,
    name: own.name || device.name,
    app: `Harbor ${APP_VERSION}`,
    os: device.os,
    signedInAt: own.signedInAt,
    lastSeen: now,
    updatedAt: now,
    endedBy: null,
    endedAt: null,
    endReason: null,
    endRefusedAt: current?.endRefusedAt ?? null,
  };
  const same =
    current &&
    current.name === entry.name &&
    current.app === entry.app &&
    current.os === entry.os &&
    now - current.lastSeen < HEARTBEAT_MS;
  if (same && !force) return;
  doc.sessions[own.id] = entry;
  writeDoc(doc);
  markSectionDirty("devices");
}

export function renameOwnSession(name: string): void {
  const account = accountId();
  if (!account) return;
  const own = readOwn(account);
  if (!own) return;
  writeOwn(account, { ...own, name: name.trim().slice(0, 60) || undefined });
  touchOwnSession(true);
}

/** Forgets this device's session for the account, at sign-out. */
export function dropOwnSession(account: string): void {
  writeOwn(account, null);
  localStorage.removeItem(ORDER_PREFIX + account);
}

/** The account was deleted: its list of devices goes, so a new account does not start with it. */
export function forgetDeletedSessions(account: string): void {
  dropOwnSession(account);
  localStorage.removeItem(DOC_LOCAL);
  emit();
}

// ---------------------------------------------------------------- reading

/**
 * Whether an end written on the account counts, as this device sees it. A sign-out counts
 * only from an older session (or the session itself); an inactivity end only if the
 * session really had not been seen for the limit when it was written. Anything else is
 * a request this device ignores, whoever wrote it.
 */
function endCounts(order: Order, s: SessionEntry, limitMs: number): boolean {
  if (!s.endedBy || !s.endedAt) return false;
  if (s.endedAt > Date.now() + SKEW_MS) return false;
  if (s.endReason === "inactive") return s.endedAt - s.lastSeen > limitMs;
  return s.endedBy === s.id || isOlder(order, s.endedBy, s.id);
}

export type SessionView = SessionEntry & {
  current: boolean;
  /** This device may sign it out: it was already on the account when this one arrived. */
  endable: boolean;
};

export function listSessions(): { sessions: SessionView[]; autoEndDays: number } {
  const account = accountId();
  const doc = readDoc();
  const own = account ? readOwn(account) : null;
  const order = account ? readOrder(account) : { seen: {}, next: 0 };
  const limit = (doc.autoEndDays ?? AUTO_END_DAYS_DEFAULT) * 24 * 3600_000;
  const sessions = Object.values(doc.sessions)
    .filter((s) => !endCounts(order, s, limit))
    .map((s) => ({
      ...s,
      current: s.id === own?.id,
      endable: !!own && s.id !== own.id && isOlder(order, own.id, s.id),
    }))
    .sort((a, b) => Number(b.current) - Number(a.current) || b.lastSeen - a.lastSeen);
  return { sessions, autoEndDays: doc.autoEndDays ?? AUTO_END_DAYS_DEFAULT };
}

// ---------------------------------------------------------------- ending

function markEnded(doc: DevicesDoc, id: string, by: string, reason: "signed-out" | "inactive") {
  const target = doc.sessions[id];
  if (!target || target.endedBy) return false;
  const now = Date.now();
  doc.sessions[id] = { ...target, endedBy: by, endedAt: now, endReason: reason, updatedAt: now };
  return true;
}

export function endSession(id: string): boolean {
  const account = accountId();
  const own = account ? readOwn(account) : null;
  if (!account || !own) return false;
  const doc = readDoc();
  if (!isOlder(readOrder(account), own.id, id)) return false;
  if (!markEnded(doc, id, own.id, "signed-out")) return false;
  writeDoc(doc);
  markSectionDirty("devices");
  flushSyncNow();
  return true;
}

/** Every session that arrived after this one. Older ones are left alone. */
export function endNewerSessions(): number {
  let ended = 0;
  for (const s of listSessions().sessions) if (s.endable && endSession(s.id)) ended += 1;
  return ended;
}

export function setAutoEndDays(days: number): void {
  if (!(AUTO_END_CHOICES as readonly number[]).includes(days)) return;
  const doc = readDoc();
  writeDoc({ ...doc, autoEndDays: days, autoEndUpdatedAt: Date.now() });
  markSectionDirty("devices");
}

let signingOut = false;

/**
 * After every pull: sign this device out if a session allowed to has ended it, refuse an
 * end request that came from a newer session, and end sessions idle past the limit.
 */
export async function settleEnds(): Promise<void> {
  const account = accountId();
  const own = account ? readOwn(account) : null;
  if (!account || !own || signingOut) return;
  const doc = readDoc();
  const order = readOrder(account);
  const mine = doc.sessions[own.id];
  const limit = (doc.autoEndDays ?? AUTO_END_DAYS_DEFAULT) * 24 * 3600_000;
  if (mine?.endedBy) {
    // Idleness is judged from this device's own record, which nobody else can write.
    const idle = Date.now() - (own.lastActive ?? own.signedInAt) > limit;
    const allowed = mine.endReason === "inactive" ? idle : isOlder(order, mine.endedBy, own.id);
    if (allowed) {
      signingOut = true;
      try {
        dropOwnSession(account);
        // Ended by another session: the vault key goes too, whatever other profiles hold.
        forgetVaultKey(account);
        await logoutAuthor();
      } finally {
        signingOut = false;
      }
      return;
    }
    const now = Date.now();
    doc.sessions[own.id] = {
      ...mine,
      endedBy: null,
      endedAt: null,
      endReason: null,
      endRefusedAt: now,
      updatedAt: now,
      lastSeen: now,
    };
    writeDoc(doc);
    markSectionDirty("devices");
    return;
  }
  let changed = false;
  for (const s of Object.values(doc.sessions)) {
    if (s.id !== own.id && Date.now() - s.lastSeen > limit) {
      changed = markEnded(doc, s.id, own.id, "inactive") || changed;
    }
  }
  if (changed) {
    writeDoc(doc);
    markSectionDirty("devices");
  }
}

// ---------------------------------------------------------------- signing out here

/**
 * At an explicit sign-out, tell the other devices this session is over, with the token
 * that is about to be revoked. One write; if it loses a race, the session simply ages out.
 */
export async function announceSignOut(token: string, account: string): Promise<void> {
  const own = readOwn(account);
  dropOwnSession(account);
  if (!own) return;
  const doc = readDoc();
  if (!markEnded(doc, own.id, own.id, "signed-out")) return;
  writeDoc(doc);
  const key = docKey("devices", ACCOUNT_SCOPE);
  // The devices section lives on the own sync service (own-backend.ts), not Harbor's server.
  await fetch(`${HARBOR_VAULT_SYNC_BASE}/sync/v1/push`, {
    method: "POST",
    headers: { "Content-Type": "application/json", Authorization: `Bearer ${token}` },
    body: JSON.stringify({ writes: [{ key, baseRev: revOf(key), value: doc }] }),
    signal: AbortSignal.timeout(2500),
  }).catch(() => {});
}

// ---------------------------------------------------------------- section

/**
 * Per session the later write wins, except that an end is sticky: a session's own
 * heartbeat written before it saw the end must not bring it back. Only the session's
 * explicit refusal, written after the end, clears it.
 */
export function mergeDevices(local: unknown, incoming: unknown): DevicesDoc {
  const a = normalizeDevices(local);
  const b = normalizeDevices(incoming);
  const sessions: Record<string, SessionEntry> = {};
  for (const id of new Set([...Object.keys(a.sessions), ...Object.keys(b.sessions)])) {
    const x = a.sessions[id];
    const y = b.sessions[id];
    if (!x || !y) {
      sessions[id] = (x ?? y)!;
      continue;
    }
    // A write dated in the future would otherwise win every merge from now on.
    const future = Date.now() + SKEW_MS;
    const later =
      y.updatedAt > future ? x : x.updatedAt > future ? y : y.updatedAt > x.updatedAt ? y : x;
    const other = later === x ? y : x;
    const result = { ...later };
    if (!result.endedBy && other.endedBy && (other.endedAt ?? 0) > (result.endRefusedAt ?? 0)) {
      result.endedBy = other.endedBy;
      result.endedAt = other.endedAt;
      result.endReason = other.endReason;
    }
    sessions[id] = result;
  }
  const auto = (b.autoEndUpdatedAt ?? 0) > (a.autoEndUpdatedAt ?? 0) ? b : a;
  return normalizeDevices({
    sessions,
    autoEndDays: auto.autoEndDays,
    autoEndUpdatedAt: auto.autoEndUpdatedAt,
  });
}

export const devicesSection: SectionAdapter = {
  read: () => {
    const doc = readDoc();
    return Object.keys(doc.sessions).length ? doc : null;
  },
  write: (_profileId, value) => {
    writeDoc(normalizeDevices(value));
    void settleEnds();
    return true;
  },
  merge: (local, incoming) => {
    observeServerDoc(incoming);
    return mergeDevices(local, incoming);
  },
};
