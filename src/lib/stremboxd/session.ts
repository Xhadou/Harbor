import { profileSecretKey } from "@/lib/profile-sync/account-signins";
import { subscribeSecretsReady } from "@/lib/secret-store";
import type { LetterboxdSession } from "./types";

const STORAGE_KEY = "harbor.letterboxd.session.v1";

const subscribers = new Set<() => void>();
let cached: LetterboxdSession | null = null;
let loaded = false;

function read(): LetterboxdSession | null {
  try {
    const raw = localStorage.getItem(profileSecretKey(STORAGE_KEY));
    if (!raw) return null;
    const parsed = JSON.parse(raw) as LetterboxdSession;
    if (
      typeof parsed?.userToken === "string" &&
      typeof parsed?.userId === "string" &&
      typeof parsed?.username === "string" &&
      typeof parsed?.loginAt === "number"
    ) {
      return parsed;
    }
    return null;
  } catch {
    return null;
  }
}

function write(session: LetterboxdSession | null): void {
  try {
    if (session) localStorage.setItem(profileSecretKey(STORAGE_KEY), JSON.stringify(session));
    else localStorage.removeItem(profileSecretKey(STORAGE_KEY));
  } catch {
    return;
  }
}

function ensureLoaded(): void {
  if (loaded) return;
  loaded = true;
  cached = read();
}

export function getLetterboxdSession(): LetterboxdSession | null {
  ensureLoaded();
  return cached;
}

export function setLetterboxdSession(session: LetterboxdSession | null): void {
  ensureLoaded();
  cached = session;
  write(session);
  for (const fn of subscribers) fn();
}

export function subscribeLetterboxdSession(fn: () => void): () => void {
  subscribers.add(fn);
  return () => {
    subscribers.delete(fn);
  };
}

// Re-read once the secret store lands, and when another device's connection arrives
// (account-signins.ts): a copy cached before then would be stale.
subscribeSecretsReady(() => {
  loaded = false;
  cached = null;
  for (const fn of subscribers) fn();
});
