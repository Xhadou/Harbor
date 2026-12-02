// A profile switch made outside the picker (account menu, Settings) plays the shorter cut
// of the entry (lib/profile-entry): the new profile's avatar comes up in the middle of the
// window and rushes the camera, the switch is made once its colour covers everything, and
// the app comes back through the ribbons. Same motion as leaving the picker, so every way
// of switching reads alike.

import { playProfileEntry, type EntryProfile } from "@/lib/profile-entry";

export type VeilProfile = EntryProfile;

export function switchProfileUnderVeil(profile: VeilProfile, commit: () => void): void {
  const playing = playProfileEntry({ variant: "switch", profile, commit });
  if (!playing) commit();
}
