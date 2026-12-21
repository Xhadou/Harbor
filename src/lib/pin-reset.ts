import { accountUsername, confirmPassword } from "./account/identity";
import type { PinLock } from "./pin-guard";
import type { Profile } from "./profiles";
import { login, logout, type User } from "./stremio";

/**
 * A forgotten PIN comes off with a password only the account's owner knows: the Harbor one, or
 * the profile's Stremio one on a device without a Harbor account. Taken off here, it is taken
 * off on every device of the account (shared-pins.ts).
 */
export type PinProof = { by: "harbor" | "stremio"; name: string };

function lockParts(lock: PinLock): { kind: "own" | "parent"; profileId: string } {
  const at = lock.indexOf(":");
  return { kind: lock.slice(0, at) as "own" | "parent", profileId: lock.slice(at + 1) };
}

export const lockedProfileId = (lock: PinLock): string => lockParts(lock).profileId;

/** A Nuvio profile's PIN is kept by Nuvio's server, so it can only be reset there. */
export function canResetPin(lock: PinLock | null | undefined): lock is PinLock {
  return !!lock && !lockedProfileId(lock).startsWith("nuvio-");
}

/** The Stremio account a profile is signed in to, its own or the one it shares. */
function stremioUser(lock: PinLock, profiles: Profile[]): User | null {
  const id = lockedProfileId(lock);
  const sharedWith = profiles.find((p) => p.id === id)?.shareStremioWith;
  const source = profiles.some((p) => p.id === sharedWith) ? sharedWith : id;
  try {
    const session = JSON.parse(localStorage.getItem(`harbor.auth.${source}`) ?? "null") as {
      user?: User;
    } | null;
    return session?.user?._id && session.user.email ? session.user : null;
  } catch {
    return null;
  }
}

/** Which password takes this PIN off; null when no account on this device can vouch for it. */
export function pinProof(lock: PinLock, profiles: Profile[]): PinProof | null {
  const harbor = accountUsername();
  if (harbor) return { by: "harbor", name: harbor };
  const stremio = stremioUser(lock, profiles);
  return stremio && { by: "stremio", name: stremio.email };
}

/** Throws unless `password` is the right one for `proof`. */
export async function proveOwner(
  proof: PinProof,
  password: string,
  lock: PinLock,
  profiles: Profile[],
): Promise<void> {
  if (proof.by === "harbor") return confirmPassword(password);
  const expected = stremioUser(lock, profiles)?._id;
  const { authKey, user } = await login(proof.name, password);
  // Only the answer was needed, not another session.
  void logout(authKey).catch(() => {});
  if (!expected || user._id !== expected) throw new Error("bad_credentials");
}

/** What to change on the profile so the PIN is off; null when it already is. */
export function withoutPin(
  lock: PinLock,
  profiles: Profile[],
): Partial<Pick<Profile, "passwordHash" | "kid">> | null {
  const { kind, profileId } = lockParts(lock);
  const profile = profiles.find((p) => p.id === profileId);
  if (!profile) return null;
  // A child's profile is opened and left with one PIN: forgotten, it is forgotten for both.
  const { passwordHash, kid } = profile;
  if (kid?.parentPinHash && kid.parentPinHash === passwordHash)
    return { passwordHash: null, kid: { ...kid, parentPinHash: null } };
  if (kind === "own") return profile.passwordHash ? { passwordHash: null } : null;
  return profile.kid?.parentPinHash ? { kid: { ...profile.kid, parentPinHash: null } } : null;
}
