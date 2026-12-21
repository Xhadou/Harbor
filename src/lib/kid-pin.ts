import type { Profile } from "./profiles";

/**
 * A child's profile has one PIN, the parent's. It is always asked for on the way out, for more
 * watch time and to delete the profile; `opens` says whether it is asked for on the way in too.
 *
 * It is kept as two hashes, since the way in is the same lock every profile has: `passwordHash`
 * for opening and `kid.parentPinHash` for the rest. TVs already read both that way.
 */
export type KidPin = { hash: string | null; opens: boolean };

type Locks = Pick<Profile, "passwordHash" | "kid">;

export function kidPinOf(profile: Locks | null | undefined): KidPin {
  const own = profile?.passwordHash ?? null;
  // A profile that had a PIN before it became a child's keeps it.
  return { hash: profile?.kid?.parentPinHash ?? own, opens: !!own };
}

export function sameKidPin(a: KidPin, b: KidPin): boolean {
  return a.hash === b.hash && (a.hash === null || a.opens === b.opens);
}

/** The two hashes a profile keeps for this PIN. */
export function kidPinHashes(pin: KidPin): {
  passwordHash: string | null;
  parentPinHash: string | null;
} {
  return { passwordHash: pin.opens ? pin.hash : null, parentPinHash: pin.hash };
}
