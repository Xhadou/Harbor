import { readProfileSecret, writeProfileSecret } from "@/lib/profile-sync/account-signins";
import { subscribeSecretsReady } from "@/lib/secret-store";
import type { PmdbSession } from "./types";

const BASE_KEY = "harbor.publicmetadb.session.v1";

const subscribers = new Set<() => void>();
let cached: PmdbSession | null = null;
let loaded = false;

function read(): PmdbSession | null {
  try {
    // One connection for the whole account, as Trakt and Simkl have: a copy an older build
    // kept per profile is adopted (the active profile's first, then the main one's).
    const raw = readProfileSecret(BASE_KEY);
    if (!raw) return null;
    const parsed = JSON.parse(raw) as PmdbSession;
    if (typeof parsed?.apiKey !== "string") return null;
    return parsed;
  } catch {
    return null;
  }
}

function write(session: PmdbSession | null): void {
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

// Module imports can read the session before the persisted secret store arrives.
if (typeof window !== "undefined") subscribeSecretsReady(resetForProfile);

export function getSession(): PmdbSession | null {
  ensureLoaded();
  return cached;
}

export function setSession(session: PmdbSession | null): void {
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

export function updateSessionUsername(username: string): void {
  const current = getSession();
  if (!current) return;
  const trimmed = username.trim();
  const updated: PmdbSession = {
    ...current,
    username: trimmed || undefined,
  };
  setSession(updated);
}

export function isAuthenticated(): boolean {
  return !!getSession()?.apiKey;
}
