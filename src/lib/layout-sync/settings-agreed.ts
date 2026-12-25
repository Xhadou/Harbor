import { SETTINGS_AGREED_PREFIX } from "@/lib/profile-sync/keys";
import { sameValue } from "@/lib/profile-sync/same-value";
import { setItemWithRecovery } from "@/lib/storage-recovery";
import { cutShort } from "./settings-repair";

/**
 * The settings a profile and the account last both held, field by field. What this device holds
 * and what arrives are each compared with it, which tells a change made here from an old value.
 */
type Fields = Record<string, unknown>;

const isFields = (v: unknown): v is Fields => !!v && typeof v === "object" && !Array.isArray(v);

function agreedSettings(profileId: string): Fields {
  try {
    const kept: unknown = JSON.parse(
      localStorage.getItem(SETTINGS_AGREED_PREFIX + profileId) ?? "null",
    );
    return isFields(kept) ? kept : {};
  } catch {
    return {};
  }
}

/** An older version's document can miss fields; what was agreed about those still stands. */
export function agreeSettings(profileId: string, doc: unknown): void {
  if (!isFields(doc)) return;
  const before = agreedSettings(profileId);
  if (cutShort(doc, before)) return;
  const next = { ...before, ...doc };
  if (sameValue(before, next)) return;
  setItemWithRecovery(SETTINGS_AGREED_PREFIX + profileId, JSON.stringify(next));
}

/**
 * `doc`, with the settings only this device has changed since. Changed on both, `doc`'s stands.
 * A document cut short by 1.0.54 (settings-repair.ts) holds switches as they once were, not what
 * someone chose, so nothing is taken from it. Unless one like it is what was agreed: then what
 * differs from that is a choice made elsewhere, on the TV.
 */
export function keepUnsent(profileId: string, mine: Fields, doc: unknown): unknown {
  if (!isFields(doc)) return doc;
  const base = agreedSettings(profileId);
  const knewCutShort = Object.keys(base).length > 0 && cutShort(base, mine);
  if (cutShort(doc, mine) && !knewCutShort) return mine;
  return Object.fromEntries(
    Object.entries(doc).map(([field, theirs]) => {
      const onlyHere =
        Object.hasOwn(base, field) &&
        Object.hasOwn(mine, field) &&
        sameValue(base[field], theirs) &&
        !sameValue(base[field], mine[field]);
      return [field, onlyHere ? mine[field] : theirs];
    }),
  );
}
