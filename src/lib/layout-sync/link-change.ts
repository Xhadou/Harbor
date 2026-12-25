import { markSectionDirty } from "@/lib/profile-sync/scheduler";
import { isStructurallyEmpty } from "@/lib/profile-sync/sections";
import type { ProfileSectionKey } from "@/lib/profile-sync/types";
import { loadEffective } from "@/lib/settings/profile-store";
import { SETTINGS_SECTIONS } from "./settings-fields";

/**
 * A profile went over to the shared settings or to its own on this device: its documents still
 * hold what it used until now. A section with nothing in it is never sent, so marking it would
 * leave it waiting for good.
 */
export function markLinkChanged(profileId: string, linked: boolean): void {
  const next = loadEffective(profileId, linked);
  for (const [section, field] of Object.entries(SETTINGS_SECTIONS)) {
    if (!isStructurallyEmpty(next[field]))
      markSectionDirty(section as ProfileSectionKey, profileId);
  }
  markSectionDirty("settings", profileId);
}
