// A profile switch made outside the picker (account menu, Settings) passes under a veil:
// the new profile's avatar comes up over a dark cover, the switch happens while nothing
// of the old profile shows, then the avatar zooms through and the cover lifts. Same
// motion as leaving the picker, so every way of switching reads alike.

export type VeilProfile = { id: string; name: string; avatar?: string | null; color?: string };

type VeilRequest = { profile: VeilProfile; commit: () => void };

let handler: ((req: VeilRequest) => void) | null = null;

/** The mounted veil registers here; with none mounted a switch just happens. */
export function registerProfileSwitchVeil(next: ((req: VeilRequest) => void) | null): void {
  handler = next;
}

export function switchProfileUnderVeil(profile: VeilProfile, commit: () => void): void {
  const reduced =
    typeof window !== "undefined" &&
    window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;
  if (!handler || reduced) {
    commit();
    return;
  }
  handler({ profile, commit });
}
