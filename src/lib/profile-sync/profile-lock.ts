export type LockableProfile = {
  id: string;
  passwordHash?: string | null;
  kid?: { parentPinHash?: string | null } | null;
};

export function isProfileLocked(profile: LockableProfile | null | undefined): boolean {
  return typeof profile?.passwordHash === "string" && profile.passwordHash.length > 0;
}

/** A child's profile that a parent PIN keeps on: leaving it takes that PIN. */
export function isHeldKid(profile: LockableProfile | null | undefined): boolean {
  return !!profile?.kid?.parentPinHash;
}

/**
 * The profile a launch starts on when the user has chosen a default one. Null leaves the last
 * profile on: a child held by a parent PIN must not get out by quitting and opening Harbor
 * again, and a default profile with a PIN has to be unlocked first.
 */
export function launchProfile<P extends LockableProfile>(
  profiles: readonly P[],
  lastActiveId: string | null,
  defaultId: string,
): P | null {
  if (!defaultId) return null;
  if (isHeldKid(profiles.find((p) => p.id === lastActiveId))) return null;
  const chosen = profiles.find((p) => p.id === defaultId);
  return chosen && !isProfileLocked(chosen) ? chosen : null;
}

/**
 * The gate of selectProfile, so it holds for every way of switching: the picker, the account
 * menu, the Dock and a paired phone. `unlocked` says the target's own PIN was just given;
 * `parentAllowed` that the parent PIN holding the child's profile being left was, which proves
 * nothing about a target with a PIN of its own.
 */
export function refuseProfileSelect(
  target: LockableProfile | null | undefined,
  sessionUnlockedIds: ReadonlySet<string>,
  opts?: { unlocked?: boolean; parentAllowed?: boolean },
  leaving?: LockableProfile | null,
): boolean {
  if (!target) return true;
  if (opts?.unlocked === true) return false;
  if (isHeldKid(leaving) && leaving?.id !== target.id && opts?.parentAllowed !== true) return true;
  if (!isProfileLocked(target)) return false;
  return !sessionUnlockedIds.has(target.id);
}
