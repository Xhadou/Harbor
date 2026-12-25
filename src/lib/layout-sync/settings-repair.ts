/**
 * Up to 1.0.54 the TV Settings page took over the `settings` section seconds after launch. From
 * then on Harbor put what arrived in that page's own copy, and answered a change with that copy:
 * no numbers and no groups of settings, and the switches as they were before the change. So a
 * device can hold changes the account never got, and the account a document that is cut short.
 *
 * Once per profile, on the first pull, this device's own values are told apart and sent.
 */
import { sameValue } from "@/lib/profile-sync/same-value";
import type { Arriving } from "@/lib/profile-sync/types";
import { setItemWithRecovery } from "@/lib/storage-recovery";

type Fields = Record<string, unknown>;

const TV_COPY = "harbor.tvsettings.v1.";
const DONE = "harbor.tvsettings.repaired.v1.";

const isFields = (v: unknown): v is Fields => !!v && typeof v === "object" && !Array.isArray(v);

/** What the TV page's copy could not hold. */
const leftOut = (v: unknown) => v === null || typeof v === "number" || isFields(v);

/** Whether `doc` misses most of the numbers and groups `whole` has. */
export function cutShort(doc: Fields, whole: Fields): boolean {
  const kinds = Object.keys(whole).filter((f) => leftOut(whole[f]));
  return kinds.filter((f) => Object.hasOwn(doc, f)).length * 2 < kinds.length;
}

/** The profile's settings and the account's are in step: there is nothing left to repair. */
export function settingsRepaired(profileId: string): void {
  try {
    if (localStorage.getItem(DONE + profileId)) return;
  } catch {
    return;
  }
  setItemWithRecovery(DONE + profileId, "1");
}

/**
 * What to take from the account's `doc` over this device's settings, or null when there is
 * nothing to repair. `mine` is to be sent afterwards. Asked again until `settingsRepaired`.
 */
export function repairSettings(
  profileId: string,
  mine: Fields,
  doc: unknown,
  defaults: Fields,
  { seen, queued, agreed }: Arriving,
): Fields | null {
  if (!isFields(doc)) return null;
  let last: unknown;
  try {
    if (localStorage.getItem(DONE + profileId)) return null;
    last = (JSON.parse(localStorage.getItem(TV_COPY + profileId) ?? "null") as Fields | null)
      ?.settings;
  } catch {
    return null;
  }
  // No copy here, so another device cut it: this one's are whole.
  if (!isFields(last) || Object.keys(last).length === 0)
    return seen && cutShort(doc, mine) ? {} : null;
  const base = last;
  const sentLast = agreed(base);
  // A change waits to be sent, or the account holds what this device wrongly sent.
  if (seen && (queued || sentLast)) return {};
  // As little from another device: nothing new.
  if (sentLast && cutShort(doc, mine)) return {};
  // Another device wrote since, and what differs from the copy was changed here. That can't be told
  // where the copy lacks the field, or where a document came in last and was put there unseen:
  // then a value somebody chose counts for more than a default.
  return Object.fromEntries(
    Object.entries(doc).filter(([f]) => {
      const held = Object.hasOwn(base, f);
      if (held && sameValue(mine[f], base[f])) return true;
      return !(held && sentLast) && sameValue(mine[f], defaults[f]);
    }),
  );
}
