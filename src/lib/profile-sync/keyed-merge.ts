/**
 * Merging one keyed store (Continue Watching entries, watched marks, library tags) between
 * devices, for the sealed per-profile sections.
 *
 * The stores themselves keep no record of what was removed: finishing a film deletes its
 * Continue Watching entry and that is all. Merged naively, the other device's older copy
 * would bring the entry straight back. So beside each store this keeps a shadow: the keys
 * the store held when it was last looked at, and when each key that has since gone was
 * found missing. The removals travel with the entries, and a removal beats any entry
 * written before it.
 *
 * Times are client clocks. Skew can let an older write win one entry; it cannot lose a
 * store, which is why this is used only for these stores and never for a layout.
 */
export type KeyedEntry = { t: number; v?: unknown };
export type KeyedDoc = { items: Record<string, KeyedEntry>; gone: Record<string, number> };
export type Shadow = { seen: Record<string, number>; gone: Record<string, number> };

/** The entry's own time, for stores whose entries carry one. */
export type Stamp = (value: unknown) => number | undefined;

const GONE_MAX = 400;

export function emptyShadow(): Shadow {
  return { seen: {}, gone: {} };
}

function numbers(raw: unknown): Record<string, number> {
  const out: Record<string, number> = {};
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) return out;
  for (const [k, v] of Object.entries(raw as Record<string, unknown>)) {
    if (k && typeof v === "number" && Number.isFinite(v)) out[k] = v;
  }
  return out;
}

export function normalizeShadow(raw: unknown): Shadow {
  const r = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
  return { seen: numbers(r.seen), gone: numbers(r.gone) };
}

export function normalizeKeyedDoc(raw: unknown): KeyedDoc {
  const r = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
  const items: Record<string, KeyedEntry> = {};
  if (r.items && typeof r.items === "object" && !Array.isArray(r.items)) {
    for (const [k, e] of Object.entries(r.items as Record<string, unknown>)) {
      if (!k || !e || typeof e !== "object") continue;
      const t = (e as { t?: unknown }).t;
      if (typeof t !== "number" || !Number.isFinite(t)) continue;
      const v = (e as { v?: unknown }).v;
      items[k] = v === undefined ? { t } : { t, v };
    }
  }
  return { items, gone: numbers(r.gone) };
}

function capNewest(map: Record<string, number>, max: number): Record<string, number> {
  const keys = Object.keys(map);
  if (keys.length <= max) return map;
  keys.sort((a, b) => map[b] - map[a]);
  const out: Record<string, number> = {};
  for (const k of keys.slice(0, max)) out[k] = map[k];
  return out;
}

/**
 * Brings the shadow in step with the store and answers the store as the wire carries it.
 * A key the shadow knew and the store no longer has was removed here. An EMPTY store is
 * never read that way: signing out of Stremio empties these stores, and that must not
 * erase the profile's history on every other device.
 */
export function trackStore(
  current: Record<string, unknown>,
  shadow: Shadow,
  now: number,
  stamp?: Stamp,
  /** Sets carry no value, only that the key is there. */
  withValues = true,
): { doc: KeyedDoc; shadow: Shadow } {
  const keys = Object.keys(current);
  const seen: Record<string, number> = {};
  const gone = { ...shadow.gone };
  const items: Record<string, KeyedEntry> = {};
  for (const key of keys) {
    const t = stamp?.(current[key]) ?? shadow.seen[key] ?? now;
    seen[key] = t;
    items[key] = withValues ? { t, v: current[key] } : { t };
    if (gone[key] !== undefined && t > gone[key]) delete gone[key];
  }
  if (keys.length > 0) {
    for (const key of Object.keys(shadow.seen)) {
      if (!(key in current)) gone[key] = Math.max(gone[key] ?? 0, now);
    }
  }
  const capped = capNewest(gone, GONE_MAX);
  return { doc: { items, gone: capped }, shadow: { seen, gone: capped } };
}

/**
 * Merges what another device holds into this store. Per key the later write wins, and a
 * removal wins over any write that is not later than it.
 */
export function mergeKeyed(
  current: Record<string, unknown>,
  shadow: Shadow,
  incoming: KeyedDoc,
  now: number,
  stamp?: Stamp,
): { next: Record<string, unknown>; shadow: Shadow; changed: boolean } {
  const mine = trackStore(current, shadow, now, stamp);
  const next = { ...current };
  const seen = { ...mine.shadow.seen };
  const gone = { ...mine.shadow.gone };
  let changed = false;
  for (const [key, entry] of Object.entries(incoming.items)) {
    if (gone[key] !== undefined && gone[key] >= entry.t) continue;
    if (seen[key] !== undefined && seen[key] >= entry.t) continue;
    next[key] = entry.v === undefined ? true : entry.v;
    seen[key] = entry.t;
    delete gone[key];
    changed = true;
  }
  for (const [key, at] of Object.entries(incoming.gone)) {
    if (seen[key] !== undefined) {
      if (seen[key] > at) continue;
      delete next[key];
      delete seen[key];
      changed = true;
    }
    gone[key] = Math.max(gone[key] ?? 0, at);
  }
  return { next, shadow: { seen, gone: capNewest(gone, GONE_MAX) }, changed };
}

/** The newest `max` entries, for a document that has to fit the section limit. */
export function capKeyedDoc(doc: KeyedDoc, max: number): KeyedDoc {
  const keys = Object.keys(doc.items);
  if (keys.length <= max) return doc;
  keys.sort((a, b) => doc.items[b].t - doc.items[a].t);
  const items: Record<string, KeyedEntry> = {};
  for (const k of keys.slice(0, max)) items[k] = doc.items[k];
  return { items, gone: doc.gone };
}
