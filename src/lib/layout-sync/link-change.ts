import { markSectionDirty } from "@/lib/profile-sync/scheduler";
import type { ProfileSectionKey } from "@/lib/profile-sync/types";
import { SETTINGS_SECTIONS } from "./settings-fields";

/**
 * A profile went over to the shared settings or to its own on this device: its documents still
 * hold what it used until now.
 */
export function markLinkChanged(profileId: string): void {
  for (const section of Object.keys(SETTINGS_SECTIONS))
    markSectionDirty(section as ProfileSectionKey, profileId);
  markSectionDirty("settings", profileId);
}
