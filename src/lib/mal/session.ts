import { readProfileSecret, writeProfileSecret } from "@/lib/profile-sync/account-signins";
import { subscribeSecretsReady } from "@/lib/secret-store";
import { MAL_CLIENT_ID } from "./config";
import type { MalSession } from "./types";

const BASE_KEY = "harbor.mal.session.v1";

const subscribers = new Set<() => void>();
let cached: MalSession | null = null;
let loaded = false;

function read(): MalSession | null {
  try {
    // One connection for the whole account, as Trakt and Simkl have: a copy an older build
    // kept per profile is adopted (the active profile's first, then the main one's).
    const raw = readProfileSecret(BASE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as MalSession;
    if (
      !MAL_CLIENT_ID ||
      parsed?.app !== MAL_CLIENT_ID ||
      typeof parsed?.accessToken !== "string" ||
      typeof parsed?.refreshToken !== "string" ||
      typeof parsed?.createdAt !== "number" ||
      typeof parsed?.expiresAt !== "number" ||
      typeof parsed?.userName !== "string"
    ) {
      return null;
    }
    return parsed;
  } catch {
    return null;
  }
}

function write(session: MalSession | null): void {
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

export function getSession(): MalSession | null {
  ensureLoaded();
  return cached;
}

export function setSession(session: MalSession | null): void {
  ensureLoaded();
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
  return Date.now() < s.expiresAt;
}
