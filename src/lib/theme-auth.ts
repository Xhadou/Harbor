import { HARBOR_API_BASE } from "@/lib/config/endpoints";
import {
  belongsToAnother,
  eraseWithAccount,
  holdArrival,
  ownerChange,
  setDeviceOwner,
  tellSwiftEditionOfDeletion,
} from "@/lib/account/device-owner";
import { safeFetch } from "@/lib/safe-fetch";

const API = `${HARBOR_API_BASE}/themes/api`;
const ORIGIN = HARBOR_API_BASE;
const LEGACY_SESSION_KEY = "harbor.theme-session";
const SESSION_PREFIX = "harbor.theme-session.";
// One Harbor sign-in for this device, whichever profile is on and whichever service feeds it.
export const SESSION_KEY = SESSION_PREFIX + "shared";
// Nuvio mode used to keep a sign-in of its own.
const NUVIO_KEY = SESSION_PREFIX + "nuvio";
const PROFILES_KEY = "harbor.profiles.v1";
const ENDED_KEY = "harbor.account.ended";
const REPAIR_FLAG = "harbor.theme-session.repaired.v2";

function isNuvioMode(): boolean {
  try {
    const explicit = localStorage.getItem("harbor.account-provider");
    if (explicit === "nuvio") return true;
    if (explicit === "stremio") return false;
    for (const key of ["harbor.settings.shared", "harbor.settings", "harbor.settings.v1"]) {
      const raw = localStorage.getItem(key);
      if (raw) {
        const parsed = JSON.parse(raw);
        if (parsed.accountProvider === "nuvio") return true;
        if (parsed.accountProvider === "stremio") return false;
      }
    }
  } catch {}
  return false;
}

function readProfilesRaw(): {
  profiles?: Array<{ id?: string; isPrimary?: boolean }>;
  activeId?: string;
} | null {
  try {
    const raw = localStorage.getItem(PROFILES_KEY);
    return raw ? JSON.parse(raw) : null;
  } catch {
    return null;
  }
}
function activeProfileId(): string {
  if (isNuvioMode()) return "nuvio";
  const s = readProfilesRaw();
  if (s && typeof s.activeId === "string" && s.activeId) return s.activeId;
  const primary = s?.profiles?.find((p) => p?.isPrimary);
  return (primary && typeof primary.id === "string" && primary.id) || "";
}
function primaryProfileId(): string {
  if (isNuvioMode()) {
    return "nuvio-1";
  }
  const s = readProfilesRaw();
  const primary = s?.profiles?.find((p) => p?.isPrimary);
  return (primary && typeof primary.id === "string" && primary.id) || activeProfileId();
}
/**
 * Whether what the active profile does may be written to the Harbor account by itself.
 * The sign-in is shared, but the account's name, picture, activity and ratings are the
 * primary profile's: another person's watching must not be published as theirs.
 */
export function isAccountOwnerProfile(): boolean {
  return isNuvioMode() || activeProfileId() === primaryProfileId();
}
/**
 * Moves a sign-in kept an older way to the one key: one per profile (the primary's here), or
 * Nuvio mode's own, which wins over the other while that mode is the one in use.
 */
function migrateSessions(): void {
  try {
    const nuvio = isNuvioMode();
    const primary = primaryProfileId();
    const profileKeys = [...(primary ? [SESSION_PREFIX + primary] : []), LEGACY_SESSION_KEY];
    const nuvioKeys = [NUVIO_KEY, SESSION_PREFIX + "nuvio-1"];
    for (const key of [...nuvioKeys, ...(nuvio ? [] : profileKeys)]) {
      const old = localStorage.getItem(key);
      if (!old) continue;
      if (!localStorage.getItem(SESSION_KEY) || (nuvio && key === NUVIO_KEY)) {
        localStorage.setItem(SESSION_KEY, old);
      }
      localStorage.removeItem(key);
    }
  } catch {
    /* ignore */
  }
}

export type AuthorBadge = {
  id: string;
  name: string;
  icon?: string | null;
  description?: string | null;
  order?: number;
};

export type Author = {
  id: string;
  username: string;
  avatar?: string | null;
  handle?: string | null;
  handleAuto?: boolean;
  handleChangeAvailableAt?: string | null;
  verified?: boolean;
  stremioLinked?: boolean;
  discordLinkMethod?: string | null;
  discordUsername?: string | null;
  badges?: AuthorBadge[];
};

export type RawUser = Author;

type Session = { token: string; refresh?: string | null; user: Author; refreshedAt?: number };

const subs = new Set<() => void>();

function absAvatar(p: unknown): string | null {
  if (typeof p !== "string" || !p) return null;
  return p.startsWith("http") ? p : `${ORIGIN}${p}`;
}

function toAuthor(u: RawUser): Author {
  return {
    id: u.id,
    username: u.username,
    avatar: absAvatar(u.avatar),
    handle: typeof u.handle === "string" ? u.handle : null,
    handleAuto: u.handleAuto === true,
    handleChangeAvailableAt:
      typeof u.handleChangeAvailableAt === "string" ? u.handleChangeAvailableAt : null,
    verified: u.verified === true,
    stremioLinked: u.stremioLinked === true,
    discordLinkMethod: typeof u.discordLinkMethod === "string" ? u.discordLinkMethod : null,
    discordUsername: typeof u.discordUsername === "string" ? u.discordUsername : null,
    badges: Array.isArray(u.badges) ? u.badges : [],
  };
}

function parseSession(raw: string | null): Session | null {
  if (!raw) return null;
  try {
    const s = JSON.parse(raw);
    if (
      typeof s?.token !== "string" ||
      typeof s?.user?.id !== "string" ||
      typeof s?.user?.username !== "string"
    )
      return null;
    return {
      token: s.token,
      refresh: typeof s.refresh === "string" ? s.refresh : null,
      refreshedAt:
        typeof s.refreshedAt === "number" && Number.isFinite(s.refreshedAt) && s.refreshedAt > 0
          ? s.refreshedAt
          : undefined,
      user: toAuthor(s.user),
    };
  } catch {
    return null;
  }
}

function readSession(): Session | null {
  try {
    return parseSession(localStorage.getItem(SESSION_KEY));
  } catch {
    return null;
  }
}

function repairCopiedSessions(): void {
  try {
    if (localStorage.getItem(REPAIR_FLAG)) return;
    localStorage.setItem(REPAIR_FLAG, "1");
    const primary = primaryProfileId();
    if (!primary) return;
    const mine = parseSession(localStorage.getItem(SESSION_PREFIX + primary));
    if (!mine) return;
    for (let i = localStorage.length - 1; i >= 0; i -= 1) {
      const k = localStorage.key(i);
      if (!k || !k.startsWith(SESSION_PREFIX)) continue;
      if (k === SESSION_PREFIX + primary || k === SESSION_KEY) continue;
      const other = parseSession(localStorage.getItem(k));
      if (other && other.user?.id && other.user.id === mine.user?.id) localStorage.removeItem(k);
    }
  } catch {
    /* ignore */
  }
}

repairCopiedSessions();
migrateSessions();
let loadedProfile = activeProfileId();
let session: Session | null = readSession();
let sessionGeneration = 0;
claimDevice();

/** The service refused this device's sign-in, and nobody has signed in or out here since. */
export function sessionEnded(): boolean {
  try {
    return localStorage.getItem(ENDED_KEY) !== null;
  } catch {
    return false;
  }
}

/** Whose sign-in that was; null when it was refused before this was noted down ("1"). */
export function endedUsername(): string | null {
  try {
    const name = localStorage.getItem(ENDED_KEY);
    return name && name !== "1" ? name : null;
  } catch {
    return null;
  }
}

function markSessionEnded(username: string | null): void {
  try {
    if (username) localStorage.setItem(ENDED_KEY, username);
    else localStorage.removeItem(ENDED_KEY);
  } catch {
    /* the notice is the only thing lost */
  }
}

function setSession(next: Session | null): void {
  if (next) markSessionEnded(null);
  if (next?.user.id !== session?.user.id) sessionGeneration += 1;
  session = next;
  loadedProfile = activeProfileId();
  try {
    if (next) localStorage.setItem(SESSION_KEY, JSON.stringify(next));
    else localStorage.removeItem(SESSION_KEY);
  } catch {
    /* ignore */
  }
  for (const fn of subs) fn();
}

/** A sign-in made before owners were written down says whose things these are. */
function claimDevice(): void {
  if (session && !ownerChange()) setDeviceOwner(session.user.id);
}

export function reloadSession(force = false): void {
  const id = activeProfileId();
  if (!force && id === loadedProfile) return;
  sessionGeneration += 1;
  loadedProfile = id;
  migrateSessions();
  session = readSession();
  claimDevice();
  for (const fn of subs) fn();
}

if (typeof window !== "undefined") {
  window.addEventListener("harbor:active-profile-changed", () => reloadSession(true));
  window.addEventListener("harbor:profiles-updated", () => reloadSession(false));
  window.addEventListener("harbor:account-provider-changed", (e: Event) => {
    const detail = (e as CustomEvent<{ provider?: string }>).detail;
    if (detail?.provider) {
      try {
        localStorage.setItem("harbor.account-provider", detail.provider);
      } catch {}
    }
    reloadSession(true);
  });
  window.addEventListener("harbor:nuvio-profile-changed", () => reloadSession(true));
  window.addEventListener("harbor:nuvio-state-changed", () => reloadSession(true));
  // The session was read when this module loaded, before the secret store that keeps it had
  // (`SECRETS_READY` in secret-store.ts).
  window.addEventListener("harbor:secrets-ready", () => reloadSession(true));
}

export function currentAuthor(): Author | null {
  return session ? session.user : null;
}

export function authToken(): string | null {
  return session ? session.token : null;
}

export function refreshTokenValue(): string | null {
  return session ? (session.refresh ?? null) : null;
}

/**
 * A sign-in to an account other than the one this device's things belong to is not applied
 * here: it waits until those are out of its way (lib/account/parked-data.ts), or the first
 * sync would send one person's profiles to the other.
 */
export function applyAuthResult(d: {
  token: string;
  refresh?: string | null;
  user: RawUser;
}): void {
  if (belongsToAnother(d.user.id)) {
    const waiting: Session = {
      token: d.token,
      refresh: d.refresh ?? null,
      user: toAuthor(d.user),
      refreshedAt: Date.now(),
    };
    holdArrival(d.user.id, JSON.stringify(waiting));
    for (const fn of subs) fn();
    return;
  }
  setDeviceOwner(d.user.id);
  sessionGeneration += 1;
  setSession({
    token: d.token,
    refresh:
      d.refresh ??
      (session?.token === d.token && session.user.id === d.user.id ? session.refresh : null),
    user: toAuthor(d.user),
    refreshedAt: Date.now(),
  });
}

export function applyServerUser(user: RawUser): void {
  if (!session || session.user.id !== user.id) return;
  setSession({ ...session, user: toAuthor(user) });
}

export function applyAvatarUrl(url: string | null): void {
  if (!session) return;
  setSession({ ...session, user: { ...session.user, avatar: url } });
}

// Token rotation preserves this scope; login, logout and profile switches invalidate it.
export function captureSessionScope(): () => boolean {
  reloadSession();
  const generation = sessionGeneration;
  const profile = loadedProfile;
  return () => generation === sessionGeneration && profile === activeProfileId();
}

const SESSION_REFRESH_MS = 6 * 60 * 60 * 1000;
type RefreshState = {
  refresh: string;
  promise?: Promise<boolean>;
  failures: number;
  retryAt: number;
  revokeOnComplete?: boolean;
};
let refreshState: RefreshState | null = null;

export function sessionRefreshDelay(): number | null {
  reloadSession();
  if (!session?.refresh) return null;
  const state = refreshState;
  const retryAt = state?.refresh === session.refresh ? state.retryAt : 0;
  const due =
    state?.refresh === session.refresh && state.failures
      ? retryAt
      : session.refreshedAt
        ? session.refreshedAt + SESSION_REFRESH_MS
        : 0;
  return Math.min(SESSION_REFRESH_MS, Math.max(0, Math.max(due, retryAt) - Date.now()));
}

export async function refreshToken(rejectedToken?: string): Promise<boolean> {
  const isCurrent = captureSessionScope();
  const captured = session;
  if (!captured) return false;
  // Another request may already have renewed the token that received this 401.
  if (rejectedToken && captured.token !== rejectedToken) return true;
  const refresh = captured.refresh;
  if (!refresh) return false;
  let state = refreshState;
  if (!state || state.refresh !== refresh) {
    state = { refresh, failures: 0, retryAt: 0 };
    refreshState = state;
  }
  if (state.promise) return (await state.promise) && isCurrent();
  if (Date.now() < state.retryAt) return false;
  const attempt = state;
  const matches = (value: Session | null) =>
    value?.user.id === captured.user.id &&
    value.token === captured.token &&
    value.refresh === refresh;
  attempt.promise = (async () => {
    try {
      const r = await safeFetch(`${API}/identity/api/token/refresh`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ refresh }),
        signal: AbortSignal.timeout(15_000),
      });
      const d = (await r.json().catch(() => null)) as {
        token?: unknown;
        refresh?: unknown;
        error?: unknown;
      } | null;
      if (attempt.revokeOnComplete) {
        if (r.ok && typeof d?.token === "string" && d.token) {
          await postAuth("logout", {}, d.token, AbortSignal.timeout(15_000)).catch(() => {});
        }
        return false;
      }
      const origin = session;
      if (!matches(origin)) return false;
      // Only an explicit invalid-refresh response is evidence of an ended session.
      if (r.status === 401 && d?.error === "refresh_invalid") {
        markSessionEnded(origin?.user.username || "1");
        setSession(null);
        return false;
      }
      if (
        !r.ok ||
        typeof d?.token !== "string" ||
        !d.token ||
        typeof d.refresh !== "string" ||
        !d.refresh
      )
        throw new Error("Refresh failed");
      setSession({ ...origin!, token: d.token, refresh: d.refresh, refreshedAt: Date.now() });
      return true;
    } catch {
      attempt.failures += 1;
      attempt.retryAt =
        Date.now() + Math.min(30_000 * 2 ** Math.min(attempt.failures - 1, 4), 300_000);
      return false;
    } finally {
      attempt.promise = undefined;
      // Requests can initiate refresh outside the background runner; reschedule its backoff too.
      for (const fn of subs) fn();
    }
  })();
  return (await attempt.promise) && isCurrent();
}

export function subscribeAuthor(fn: () => void): () => void {
  subs.add(fn);
  return () => {
    subs.delete(fn);
  };
}

async function postAuth(
  path: string,
  body: Record<string, unknown>,
  bearer?: string,
  signal?: AbortSignal,
) {
  const headers: Record<string, string> = { "Content-Type": "application/json" };
  if (bearer) headers.Authorization = `Bearer ${bearer}`;
  const r = await safeFetch(`${API}/auth/${path}`, {
    method: "POST",
    headers,
    body: JSON.stringify(body),
    signal,
  });
  const d = await r.json().catch(() => ({}));
  if (!r.ok) throw new Error(d.error || "Request failed.");
  return d;
}

type SignOutHook = (token: string, accountId: string) => Promise<void>;
const signOutHooks = new Set<SignOutHook>();

/**
 * Runs at an explicit sign-out with the token being given up, after it is cleared locally
 * and before the server revokes it, so a device can say it is leaving. Bounded: the
 * revocation never waits more than a few seconds for it.
 */
export function onSignOutWithToken(hook: SignOutHook): () => void {
  signOutHooks.add(hook);
  return () => {
    signOutHooks.delete(hook);
  };
}

/** Clears this device's sign-in and tells the app whose it was; `deleted` when that account is gone. */
function clearSignIn(deleted: boolean): string | null {
  const signedOut = session?.user?.id ?? null;
  if (refreshState && refreshState.refresh === session?.refresh)
    refreshState.revokeOnComplete = true;
  refreshState = null;
  sessionGeneration += 1;
  markSessionEnded(null);
  setSession(null);
  // The account vault forgets this account's key on this device (see vault-keys.ts).
  if (signedOut && typeof window !== "undefined") {
    try {
      window.dispatchEvent(
        new CustomEvent("harbor:harbor-signed-out", { detail: { accountId: signedOut, deleted } }),
      );
    } catch {
      // Signing out never fails over a notice; the key then stays until the next sign-out.
    }
  }
  return signedOut;
}

/**
 * After the service deleted the account: there is nothing left to say goodbye to or revoke,
 * and what the account kept on this device goes with it at the restart that follows.
 */
export function forgetDeletedAccount(): void {
  if (session) {
    eraseWithAccount(session.user.id);
    tellSwiftEditionOfDeletion(session.user.id);
  }
  clearSignIn(true);
}

export async function logoutAuthor(): Promise<void> {
  reloadSession();
  const token = authToken();
  const signedOut = clearSignIn(false);
  if (token && signedOut && signOutHooks.size > 0) {
    await Promise.race([
      Promise.allSettled([...signOutHooks].map((hook) => hook(token, signedOut))),
      new Promise((r) => setTimeout(r, 3000)),
    ]);
  }
  if (token) await postAuth("logout", {}, token, AbortSignal.timeout(15_000)).catch(() => {});
}
