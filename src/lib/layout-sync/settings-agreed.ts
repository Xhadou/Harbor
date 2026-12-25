import { setItemWithRecovery } from "@/lib/storage-recovery";

/**
 * The settings a profile and the account last both held, field by field. What this device holds
 * and what arrives are each compared with it, which tells a change made here from an old value.
 */
type Fields = Record<string, unknown>;

const AGREED = "harbor.sync.settings.agreed.";

const isFields = (v: unknown): v is Fields => !!v && typeof v === "object" && !Array.isArray(v);
const same = (a: unknown, b: unknown) => JSON.stringify(a) === JSON.stringify(b);

function agreedSettings(profileId: string): Fields {
  try {
    const kept: unknown = JSON.parse(localStorage.getItem(AGREED + profileId) ?? "null");
    return isFields(kept) ? kept : {};
  } catch {
    return {};
  }
}

/** A document from 1.0.54 can miss fields; what was agreed about those still stands. */
export function agreeSettings(profileId: string, doc: unknown): void {
  if (!isFields(doc)) return;
  const before = agreedSettings(profileId);
  const next = { ...before, ...doc };
  if (!same(before, next)) setItemWithRecovery(AGREED + profileId, JSON.stringify(next));
}

/** `doc`, with the settings only this device has changed since. Changed on both, `doc`'s stands. */
export function keepUnsent(profileId: string, mine: Fields, doc: unknown): unknown {
  if (!isFields(doc)) return doc;
  const base = agreedSettings(profileId);
  return Object.fromEntries(
    Object.entries(doc).map(([field, theirs]) => {
      const onlyHere =
        Object.hasOwn(base, field) &&
        Object.hasOwn(mine, field) &&
        same(base[field], theirs) &&
        !same(base[field], mine[field]);
      return [field, onlyHere ? mine[field] : theirs];
    }),
  );
}
