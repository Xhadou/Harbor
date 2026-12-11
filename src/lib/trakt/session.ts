import { readProfileSecret, writeProfileSecret } from "@/lib/profile-sync/account-signins";
import { subscribeSecretsReady } from "@/lib/secret-store";
import { clearPendingStops } from "./pending-sync";
import { REFRESH_THRESHOLD_SEC, TRAKT_CLIENT_ID } from "./config";
import type { TraktSession } from "./types";

const BASE_KEY = "harbor.trakt.session.v1";

const subscribers = new Set<() => void>();
let cached: TraktSession | null = null;
let loaded = false;

function read(): TraktSession | null {
  try {
    const raw = readProfileSecret(BASE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as TraktSession;
    const usable =
      parsed?.app === TRAKT_CLIENT_ID &&
      typeof parsed.accessToken === "string" &&
      typeof parsed.refreshToken === "string" &&
      typeof parsed.createdAt === "number" &&
      typeof parsed.expiresIn === "number";
    return usable ? parsed : null;
  } catch {
    return null;
  }
}

function write(session: TraktSession | null): void {
  try {
    writeProfileSecret(BASE_KEY, session ? JSON.stringify(session) : null);
  } catch {
    return;
  }
}

function ensureLoaded(): void {
  if (loaded) return;
  loaded = true;
  cached = read();
}

export function resetForProfile(): void {
  loaded = false;
  cached = null;
  for (const fn of subscribers) fn();
}

// A reader that mounted before the persisted store landed cached a null session, and
// nothing cleared it: the account stayed signed out for the whole run while its calls
// went out without a token. The store announcing itself must re-arm this module.
subscribeSecretsReady(resetForProfile);

export function getSession(): TraktSession | null {
  ensureLoaded();
  return cached;
}

export function setSession(session: TraktSession | null): void {
  ensureLoaded();
  if (!session || !cached || session.username !== cached.username) {
    clearPendingStops();
  }
  cached = session;
  write(session);
  for (const fn of subscribers) fn();
}

export function subscribeSession(fn: () => void): () => void {
  subscribers.add(fn);
  return () => {
    subscribers.delete(fn);
  };
}

export function isAuthenticated(): boolean {
  const s = getSession();
  if (!s) return false;
  return Date.now() / 1000 < s.createdAt + s.expiresIn + REFRESH_THRESHOLD_SEC;
}

export function shouldRefresh(): boolean {
  const s = getSession();
  if (!s) return false;
  const expiresAt = s.createdAt + s.expiresIn;
  const now = Date.now() / 1000;
  return now > expiresAt - REFRESH_THRESHOLD_SEC;
}

export function isAccessTokenStillValid(): boolean {
  const s = getSession();
  if (!s) return false;
  return Date.now() / 1000 < s.createdAt + s.expiresIn;
}
