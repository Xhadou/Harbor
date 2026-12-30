import { removeMediaServerConnections } from "./media-server/connections";
import { forgetPinTries } from "./pin-guard";
import { secretKeys, setSecret } from "./secret-store";
import { setDeleteWatchedRule } from "./download/storage-prefs";
import { forgetUsageOf } from "./usage/desk";

/** Whether a key is this profile's: its id is one of the parts the key is made of. */
function belongsTo(key: string, id: string): boolean {
  return key.startsWith("harbor.") && key.split(/[.:|]/).includes(id);
}

/**
 * Everything a removed profile kept on this device. Matched on the id rather than on a list
 * of stores: a list had to be told about every new store, and what it missed (sign-ins,
 * searches, watch history) outlived the profile.
 */
export function purgeProfileStorage(id: string): void {
  if (!id) return;
  forgetUsageOf(id);
  setDeleteWatchedRule(id, "never");
  try {
    forgetPinTries(id);
    removeMediaServerConnections(id);
    const mine: string[] = [];
    for (let index = 0; index < localStorage.length; index += 1) {
      const key = localStorage.key(index);
      if (key && belongsTo(key, id)) mine.push(key);
    }
    for (const key of mine) localStorage.removeItem(key);
  } catch {
    /* ignore */
  }
  // In the app the sign-ins are not in browser storage, and listing that does not show them.
  for (const key of secretKeys()) if (belongsTo(key, id)) setSecret(key, null);
}
