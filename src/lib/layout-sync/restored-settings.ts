import { syncIdFor } from "@/lib/profile-sync/id-map";
import { readJson, removeKey } from "@/lib/profile-sync/keys";
import { enqueueDirty } from "@/lib/profile-sync/queue";
import { readLocalRoster } from "@/lib/profile-sync/roster-store";
import { docKey } from "@/lib/profile-sync/sections";
import type { ProfileSectionKey } from "@/lib/profile-sync/types";
import { setItemWithRecovery } from "@/lib/storage-recovery";
import { SETTINGS_SECTIONS } from "./settings-fields";

const RESTORED_KEY = "harbor.settings-restored.v1";

/**
 * A backup put settings back. Until the page is loaded again it holds the earlier ones, and it
 * sends what waits as it closes: what is queued now would be dropped as sent already.
 */
export function noteSettingsRestored(): void {
  setItemWithRecovery(RESTORED_KEY, "1");
}

/** At launch: settings a backup put back are changes like any other, to be sent. */
export function queueRestoredSettings(): void {
  if (readJson(RESTORED_KEY, null) == null) return;
  removeKey(RESTORED_KEY);
  const sections = [...Object.keys(SETTINGS_SECTIONS), "settings"] as ProfileSectionKey[];
  for (const { id } of readLocalRoster()) {
    const syncId = syncIdFor(id);
    if (syncId) for (const section of sections) enqueueDirty(docKey(section, syncId));
  }
}
