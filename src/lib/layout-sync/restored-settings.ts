import { syncIdFor } from "@/lib/profile-sync/id-map";
import {
  REVS_KEY,
  SENT_KEY,
  SETTINGS_AGREED_PREFIX,
  readJson,
  removeKey,
} from "@/lib/profile-sync/keys";
import { enqueueDirty } from "@/lib/profile-sync/queue";
import { readLocalRoster } from "@/lib/profile-sync/roster-store";
import { docKey, parseDocKey } from "@/lib/profile-sync/sections";
import type { ProfileSectionKey } from "@/lib/profile-sync/types";
import { setItemWithRecovery } from "@/lib/storage-recovery";
import { SETTINGS_SECTIONS } from "./settings-fields";

const RESTORED_KEY = "harbor.settings-restored.v1";

const sections = [...Object.keys(SETTINGS_SECTIONS), "settings"] as ProfileSectionKey[];

type Notes = Record<string, unknown>;

const isNotes = (v: unknown): v is Notes => !!v && typeof v === "object" && !Array.isArray(v);

/**
 * A backup also holds how far this device had come with the account when it was made. Put back for
 * the settings, that would make the restored ones look like nothing new, and the account's newer
 * ones would replace them: what is known now stands. `data` is changed in place.
 */
export function keepSettingsProgress(data: Record<string, string>): void {
  for (const key of [REVS_KEY, SENT_KEY]) {
    const now = readJson<unknown>(key, null);
    if (data[key] == null || !isNotes(now)) continue;
    let then: unknown;
    try {
      then = JSON.parse(data[key]);
    } catch {
      continue;
    }
    if (!isNotes(then)) continue;
    const ofSettings = Object.entries(now).filter(([doc]) => {
      const section = parseDocKey(doc)?.section;
      return section != null && (sections as string[]).includes(section);
    });
    data[key] = JSON.stringify({ ...then, ...Object.fromEntries(ofSettings) });
  }
  for (const key of Object.keys(data)) {
    if (!key.startsWith(SETTINGS_AGREED_PREFIX)) continue;
    const now = localStorage.getItem(key);
    if (now != null) data[key] = now;
  }
}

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
  for (const { id } of readLocalRoster()) {
    const syncId = syncIdFor(id);
    if (syncId) for (const section of sections) enqueueDirty(docKey(section, syncId));
  }
}
