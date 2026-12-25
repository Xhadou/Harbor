import { ACCOUNT_KEY } from "@/lib/profile-sync/keys";
import { getSecret, setSecret } from "@/lib/secret-store";

/**
 * Whose things this device holds. Signing out hides them and leaves them where they are, so
 * the next sign-in has to say whether it is their owner coming back or somebody else, whose
 * account must never meet them. Moving them aside is lib/account/parked-data.ts.
 */
const OWNER_KEY = "harbor.account.owner";
const CHANGE_KEY = "harbor.account.change";
/** The accounts whose things are put away here, by id. */
const AWAY_KEY = "harbor.account.away";
/** The sign-in that waits for the change. Under the session's prefix, so it is kept as a secret. */
const ARRIVING_KEY = "harbor.theme-session.arriving";
/** The sign-ins of an account whose things are put away, under its id. */
export const PARKED_SECRETS_PREFIX = "harbor.parked-secrets.v1.";

export type OwnerChange = {
  /** Whose things are here now. */
  from: string;
  /** Who takes the device over; null when `from` was deleted and nobody has signed in yet. */
  to: string | null;
  /**
   * How far it got, so a quit in the middle is carried on and not started over: what was here
   * is put away (or is not to be kept), then it is gone from its place.
   */
  stage?: "parked" | "cleared";
};

function read(key: string): string {
  try {
    return localStorage.getItem(key) ?? "";
  } catch {
    return "";
  }
}

/** Empty for things no account has ever claimed: the first one to sign in takes them up. */
export function deviceOwner(): string {
  // Before this was written down, the account the sync was bound to is the evidence there is.
  return read(OWNER_KEY) || read(ACCOUNT_KEY);
}

export function setDeviceOwner(accountId: string): void {
  if (accountId && read(OWNER_KEY) !== accountId) localStorage.setItem(OWNER_KEY, accountId);
}

function putAway(): string[] {
  try {
    const ids = JSON.parse(read(AWAY_KEY) || "[]") as unknown;
    return Array.isArray(ids) ? ids.filter((id) => typeof id === "string") : [];
  } catch {
    return [];
  }
}

export function notePutAway(accountId: string, away: boolean): void {
  const ids = putAway().filter((id) => id !== accountId);
  if (away) ids.push(accountId);
  if (ids.length > 0) localStorage.setItem(AWAY_KEY, JSON.stringify(ids));
  else localStorage.removeItem(AWAY_KEY);
}

/** Whether `accountId` has to wait: its own things are not the ones in place here. */
export function belongsToAnother(accountId: string): boolean {
  if (!accountId) return false;
  // Half way through a change, not even the owner's things are all in their place.
  if (ownerChange()) return true;
  const owner = deviceOwner();
  return owner ? owner !== accountId : putAway().includes(accountId);
}

export function ownerChange(): OwnerChange | null {
  try {
    const change = JSON.parse(read(CHANGE_KEY) || "null") as OwnerChange | null;
    return change && typeof change.from === "string" ? change : null;
  } catch {
    return null;
  }
}

export function writeOwnerChange(change: OwnerChange | null): void {
  if (change) localStorage.setItem(CHANGE_KEY, JSON.stringify(change));
  else localStorage.removeItem(CHANGE_KEY);
}

/** Another account signed in: its session is held back until the device has changed hands. */
export function holdArrival(accountId: string, session: string): void {
  localStorage.setItem(ARRIVING_KEY, session);
  const from = deviceOwner();
  // With no owner there is nobody to keep anything for: a deleted account left it that way.
  const fresh: OwnerChange = { from, to: accountId, ...(from ? {} : { stage: "parked" }) };
  writeOwnerChange({ ...fresh, ...ownerChange(), to: accountId });
}

export function takeArrival(): string | null {
  const session = read(ARRIVING_KEY) || null;
  localStorage.removeItem(ARRIVING_KEY);
  return session;
}

/** The account was deleted: what it kept here goes with it. */
export function eraseWithAccount(accountId: string): void {
  const change = ownerChange();
  const leaving = change?.from === accountId ? change : { from: accountId, to: null };
  writeOwnerChange({ stage: "parked", ...leaving });
}

/**
 * The accounts deleted in one of the two Mac editions, for the other to clear what it holds of
 * them at its next start. Kept with the secrets, the one place both read (SharedSession.swift).
 */
const ERASED_THERE = "harbor.account.erased.react";
const ERASED_HERE = "harbor.account.erased.swift";

function erasedIn(key: string): string[] {
  try {
    const ids = JSON.parse(getSecret(key) ?? "[]") as unknown;
    return Array.isArray(ids) ? ids.filter((id) => typeof id === "string") : [];
  } catch {
    return [];
  }
}

/** Only where the Swift edition has been: elsewhere nobody would ever take the word away. */
export function tellSwiftEditionOfDeletion(accountId: string): void {
  if (getSecret(ERASED_HERE) === null) return;
  const ids = new Set([...erasedIn(ERASED_HERE), accountId]);
  setSecret(ERASED_HERE, JSON.stringify([...ids]));
}

export const accountsDeletedInSwiftEdition = () => erasedIn(ERASED_THERE);
export const forgetDeletedInSwiftEdition = () => setSecret(ERASED_THERE, null);

/** What a finished change leaves behind: the new owner, and their sign-in in its usual place. */
export function finishOwnerChange(to: string | null, sessionKey: string): void {
  const session = takeArrival();
  if (to) notePutAway(to, false);
  if (to && session) localStorage.setItem(sessionKey, session);
  if (to) localStorage.setItem(OWNER_KEY, to);
  else localStorage.removeItem(OWNER_KEY);
  writeOwnerChange(null);
}
