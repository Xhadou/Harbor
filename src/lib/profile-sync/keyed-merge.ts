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
 * store, which is why this is used only for these stores and never for a layout. A time
 * more than a day ahead of this device's clock is taken as now: kept as it came, it would
 * outrank every removal and every rewatch until the real clock caught up.
 *
 * Removal records are kept for 90 days. A device that stays away longer can bring back
 * what was removed meanwhile; that is the price of the records not growing for ever.
 */
export type KeyedEntry = { t: number; v?: unknown };
export type KeyedDoc = { items: Record<string, KeyedEntry>; gone: Record<string, number> };
export type Shadow = { seen: Record<string, number>; gone: Record<string, number> };

/** The entry's own time, for stores whose entries carry one. */
export type Stamp = (value: unknown, key: string) => number | undefined;
/** What an entry both sides have becomes; `mine` is undefined when only the other had it. */
export type Combine = (mine: unknown, theirs: unknown) => unknown;

const DAY = 24 * 60 * 60 * 1000;
const GONE_KEEP_MS = 90 * DAY;
/** However recent, no more removal records than this travel or stay. */
const GONE_MAX = 5000;
const AHEAD_MS = DAY;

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

/** Drops the removal records that no longer travel: too old, or more than are kept. */
export function pruneGone(gone: Record<string, number>, now: number): Record<string, number> {
  const kept = Object.keys(gone).filter((k) => gone[k] >= now - GONE_KEEP_MS);
  if (kept.length > GONE_MAX) {
    kept.sort((a, b) => gone[b] - gone[a]);
    kept.length = GONE_MAX;
  }
  const out: Record<string, number> = {};
  for (const k of kept) out[k] = gone[k];
  return out;
}

function notAhead(t: number, now: number, fallback = now): number {
  return t > now + AHEAD_MS ? fallback : t;
}

/**
 * Brings the shadow in step with the store and answers the store as the wire carries it.
 * A key the shadow knew and the store no longer has was removed here, down to the last
 * one. A store that is not there at all (`null`) is never read that way: signing out of
 * Stremio deletes these stores, and that must not erase the profile's history on every
 * other device.
 */
export function trackStore(
  store: Record<string, unknown> | null,
  shadow: Shadow,
  now: number,
  stamp?: Stamp,
  /** Sets carry no value, only that the key is there. */
  withValues = true,
): { doc: KeyedDoc; shadow: Shadow } {
  const current = store ?? {};
  const seen: Record<string, number> = {};
  const gone = { ...shadow.gone };
  const items: Record<string, KeyedEntry> = {};
  for (const key of Object.keys(current)) {
    const known = shadow.seen[key];
    // The time remembered for a key whose own time runs ahead, so it stays the same.
    const t = notAhead(
      stamp?.(current[key], key) ?? known ?? now,
      now,
      known !== undefined ? notAhead(known, now) : now,
    );
    seen[key] = t;
    items[key] = withValues ? { t, v: current[key] } : { t };
    if (gone[key] !== undefined && t > gone[key]) delete gone[key];
  }
  if (store) {
    for (const key of Object.keys(shadow.seen)) {
      if (!(key in current)) gone[key] = Math.max(gone[key] ?? 0, now);
    }
  }
  const kept = pruneGone(gone, now);
  return { doc: { items, gone: kept }, shadow: { seen, gone: kept } };
}

/**
 * Merges what another device holds into this store. Per key the later write wins, and a
 * removal wins over any write that is not later than it.
 *
 * With `combine`, two copies written at the same time are brought to one: without that, two
 * devices describing one entry differently would each go on sending their own.
 */
export function mergeKeyed(
  current: Record<string, unknown> | null,
  shadow: Shadow,
  incoming: KeyedDoc,
  now: number,
  stamp?: Stamp,
  combine?: Combine,
): { next: Record<string, unknown>; shadow: Shadow; changed: boolean } {
  const mine = trackStore(current, shadow, now, stamp);
  const next = { ...current };
  const seen = { ...mine.shadow.seen };
  const gone = { ...mine.shadow.gone };
  let changed = false;
  for (const [key, entry] of Object.entries(incoming.items)) {
    const t = notAhead(entry.t, now);
    if (gone[key] !== undefined && gone[key] >= t) continue;
    if (seen[key] !== undefined && seen[key] >= t) {
      if (!combine || seen[key] > t) continue;
      const both = combine(next[key], entry.v);
      if (JSON.stringify(both) === JSON.stringify(next[key])) continue;
      next[key] = both;
      changed = true;
      continue;
    }
    next[key] = combine ? combine(next[key], entry.v) : entry.v === undefined ? true : entry.v;
    seen[key] = t;
    delete gone[key];
    changed = true;
  }
  for (const [key, when] of Object.entries(incoming.gone)) {
    const at = notAhead(when, now);
    if (seen[key] !== undefined) {
      if (seen[key] > at) continue;
      delete next[key];
      delete seen[key];
      changed = true;
    }
    gone[key] = Math.max(gone[key] ?? 0, at);
  }
  return { next, shadow: { seen, gone: pruneGone(gone, now) }, changed };
}

export type Trimmed = { payload: Record<string, KeyedDoc>; dropped: number };

type Candidate = { store: string; key: string; t: number };

function candidates(payload: Record<string, KeyedDoc>, field: "items" | "gone"): Candidate[] {
  const out: Candidate[] = [];
  for (const [store, doc] of Object.entries(payload)) {
    for (const [key, entry] of Object.entries(doc[field])) {
      out.push({ store, key, t: typeof entry === "number" ? entry : entry.t });
    }
  }
  return out.sort((a, b) => a.t - b.t);
}

function without(
  payload: Record<string, KeyedDoc>,
  field: "items" | "gone",
  drop: Candidate[],
): Record<string, KeyedDoc> {
  const out: Record<string, KeyedDoc> = {};
  for (const [store, doc] of Object.entries(payload)) {
    out[store] = { items: { ...doc.items }, gone: { ...doc.gone } };
  }
  for (const c of drop) delete out[c.store][field][c.key];
  return out;
}

/**
 * Drops the oldest entries of a sealed payload's stores until `sizeOf` (the real sealed
 * size) is within `budget`; the newest are kept. Removal records go only once no entry is
 * left, newest kept, since they are what stops an older copy elsewhere bringing a title
 * back. Null when even that does not fit. Mirrors the TV's trimToBudget (SyncTrim.kt).
 *
 * The sealed size is not proportional to the entry count (it is compressed), so each
 * round drops a little more than the overshoot suggests, and from the fifth round on at
 * least half of what is left.
 */
export async function trimKeyedPayload(
  payload: Record<string, KeyedDoc>,
  budget: number,
  sizeOf: (payload: Record<string, KeyedDoc>) => Promise<number>,
): Promise<Trimmed | null> {
  let current = payload;
  let size = await sizeOf(current);
  let dropped = 0;
  if (size <= budget) return { payload: current, dropped };
  for (const field of ["items", "gone"] as const) {
    for (let round = 0; ; round += 1) {
      const all = candidates(current, field);
      if (all.length === 0) break;
      let n = Math.ceil(all.length * ((size - budget) / size + 0.05));
      if (round >= 4) n = Math.max(n, Math.floor(all.length / 2));
      n = Math.min(Math.max(n, 1), all.length);
      current = without(current, field, all.slice(0, n));
      dropped += n;
      size = await sizeOf(current);
      if (size <= budget) return { payload: current, dropped };
    }
  }
  return null;
}
