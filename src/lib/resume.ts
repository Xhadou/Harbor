import type { ExternalCwSource } from "@/lib/stremio";
import { RESUME_OWNER_KEY, resumeStore } from "./cw-profile";
import { primaryLoginHolder, type LoginProfile } from "./shared-login";
import { isNuvioProviderActive as isNuvioMode, getNuvioActiveSlot } from "./active-profile-id";

const KEY = "harbor.resume";
const PRIVATE_PREFIX = "harbor.resume.private.v1.";

let cachedNuvioAccountRaw: string | null = null;
let cachedNuvioAccountId = "anon";

function nuvioAccountId(): string {
  try {
    const raw =
      localStorage.getItem("harbor.nuvio.state.v1") ?? localStorage.getItem("harbor.nuvio.state");
    if (raw === cachedNuvioAccountRaw) return cachedNuvioAccountId;
    cachedNuvioAccountRaw = raw;
    if (raw) {
      const parsed = JSON.parse(raw);
      if (parsed?.session?.user?.id) {
        cachedNuvioAccountId = String(parsed.session.user.id);
        return cachedNuvioAccountId;
      }
    }
  } catch {}
  cachedNuvioAccountId = "anon";
  return "anon";
}

function effectiveOwner(ownerId?: string): string | undefined {
  if (ownerId && ownerId.startsWith("nuvio-")) return ownerId;
  if (isNuvioMode()) {
    return `nuvio-${getNuvioActiveSlot()}`;
  }
  return ownerId;
}

function ownKey(profileId: string): string {
  return profileId.startsWith("nuvio-")
    ? `${PRIVATE_PREFIX}${nuvioAccountId()}.${profileId}`
    : PRIVATE_PREFIX + profileId;
}

/** Where a profile's positions are read: its own list, or the device's first one. */
function readKey(ownerId?: string): string {
  const eff = effectiveOwner(ownerId);
  if (eff?.startsWith("nuvio-")) return ownKey(eff);
  const { own } = resumeStore();
  return own ? ownKey(own) : KEY;
}

/**
 * Where a playback by `owner` is kept. The shared list also keeps a copy under the owner,
 * for when its Continue Watching becomes private; any other list is the owner's alone, so
 * one profile never moves another's position.
 */
function playedKeys(owner: string): string[] {
  if (owner.startsWith("nuvio-")) return [ownKey(owner)];
  const { own } = resumeStore(owner);
  return [...new Set([own ? ownKey(own) : KEY, ownKey(owner)])];
}

/**
 * Where a position nobody played here goes: one read from the Stremio cloud or from a tracker
 * (`source`). Under a profile keeping its progress apart, what its login's cloud holds goes to
 * that login's list, and a tracker's position is nobody's here, so it is not kept.
 */
function importedKey(source?: ExternalCwSource): string | null {
  const { own, apart } = resumeStore();
  if (apart && source) return null;
  const list = apart ? apart.own : own;
  return list ? ownKey(list) : KEY;
}

function resumeTargetKeys(rawOwner?: string): string[] {
  const eff = effectiveOwner(rawOwner);
  return eff ? playedKeys(eff) : [readKey()];
}

type Entry = { ms: number; t: number; s?: number; pct?: number; source?: ExternalCwSource };

function entryKey(id: string, season?: number, episode?: number): string {
  if (typeof season === "number" && typeof episode === "number") {
    return `${id}|s${season}e${episode}`;
  }
  return id;
}

const parsedResume = new Map<string, { raw: string | null; entries: Record<string, Entry> }>();

function readAll(key = readKey()): Record<string, Entry> {
  try {
    const raw = localStorage.getItem(key);
    const cached = parsedResume.get(key);
    if (cached && cached.raw === raw) return cached.entries;
    const entries = raw ? (JSON.parse(raw) as Record<string, Entry>) : {};
    parsedResume.set(key, { raw, entries });
    return entries;
  } catch {
    return {};
  }
}

function writeAll(all: Record<string, Entry>, key: string, acknowledged = false): void {
  try {
    const raw = JSON.stringify(all);
    localStorage.setItem(key, raw);
    parsedResume.set(key, { raw, entries: all });
  } catch (error) {
    parsedResume.delete(key);
    if (acknowledged) throw error;
  }
}

export function saveResumeMs(
  id: string,
  ms: number,
  season?: number,
  episode?: number,
  displaySeason?: number,
  pct?: number,
  source?: ExternalCwSource,
  ownerId?: string,
  atTimestamp?: number,
): void {
  if (!Number.isFinite(ms) || ms < 0) return;
  if (typeof season === "number" && typeof episode === "number") {
    if (season < 0 || episode < 1) return;
  }
  const s = typeof displaySeason === "number" && displaySeason >= 1 ? displaySeason : undefined;
  const p = pct !== undefined && Number.isFinite(pct) && pct >= 0 && pct <= 1 ? pct : undefined;
  const entry: Entry = {
    ms,
    t: atTimestamp && atTimestamp > 0 ? atTimestamp : Date.now(),
    ...(s !== undefined ? { s } : {}),
    ...(p !== undefined ? { pct: p } : {}),
    ...(source !== undefined ? { source } : {}),
  };
  // Imported/cloud progress never establishes a profile's playback ownership.
  const eff = effectiveOwner(ownerId);
  const imported = eff ? null : importedKey(source);
  for (const key of eff ? playedKeys(eff) : imported ? [imported] : []) {
    const all = readAll(key);
    all[entryKey(id, season, episode)] = entry;
    writeAll(all, key);
  }
}

export function saveResumeBatch(
  entries: {
    id: string;
    ms: number;
    season?: number;
    episode?: number;
    t?: number;
    pct?: number;
    source?: ExternalCwSource;
  }[],
  ownerId?: string,
): void {
  if (entries.length === 0) return;
  const eff = effectiveOwner(ownerId);
  const now = Date.now();
  const byKey = new Map<string, Record<string, Entry>>();
  for (const e of entries) {
    if (!Number.isFinite(e.ms) || e.ms < 0) continue;
    if (typeof e.season === "number" && typeof e.episode === "number") {
      if (e.season < 0 || e.episode < 1) continue;
    }
    const p =
      e.pct !== undefined && Number.isFinite(e.pct) && e.pct >= 0 && e.pct <= 1 ? e.pct : undefined;
    const key = eff?.startsWith("nuvio-") ? ownKey(eff) : importedKey(e.source);
    if (!key) continue;
    const all = byKey.get(key) ?? readAll(key);
    byKey.set(key, all);
    all[entryKey(e.id, e.season, e.episode)] = {
      ms: e.ms,
      t: e.t ?? now,
      ...(p !== undefined ? { pct: p } : {}),
      ...(e.source !== undefined ? { source: e.source } : {}),
    };
  }
  for (const [key, all] of byKey) writeAll(all, key);
}

export function readResumeMs(
  id: string,
  season?: number,
  episode?: number,
  ownerId?: string,
): number {
  const all = readAll(readKey(ownerId));
  return all[entryKey(id, season, episode)]?.ms ?? 0;
}

export function readResumeEntry(
  id: string,
  season?: number,
  episode?: number,
  ownerId?: string,
): { ms: number; t: number; s?: number; pct?: number; source?: ExternalCwSource } | null {
  const all = readAll(readKey(ownerId));
  const e = all[entryKey(id, season, episode)];
  return e
    ? {
        ms: e.ms,
        t: e.t,
        ...(e.s !== undefined ? { s: e.s } : {}),
        ...(e.pct !== undefined ? { pct: e.pct } : {}),
        ...(e.source !== undefined ? { source: e.source } : {}),
      }
    : null;
}

/** Every position of the active profile, by title and episode. */
export function resumeEntries(): Readonly<Record<string, { ms: number; t: number }>> {
  return readAll();
}

/**
 * Writes down whose login the device's first list belongs to, before the primary role can
 * move. A record of a profile that has since gone is replaced.
 */
export function claimSharedResume(profiles: readonly LoginProfile[]): void {
  try {
    const recorded = localStorage.getItem(RESUME_OWNER_KEY);
    if (recorded && profiles.some((p) => p.id === recorded)) return;
    const holder = primaryLoginHolder(profiles);
    if (holder) localStorage.setItem(RESUME_OWNER_KEY, holder);
  } catch {
    /* worked out from the primary until it can be kept */
  }
}

/**
 * `heir` takes over the login `from` held, and with it the login's list of positions. Its own
 * positions win over the ones already there.
 */
export function inheritResume(from: string, heir: string): void {
  const { own, apart } = resumeStore(from);
  const list = apart ? apart.own : own;
  const theirs = readAll(list ? ownKey(list) : KEY);
  writeAll({ ...theirs, ...readAll(ownKey(heir)) }, list ? ownKey(heir) : KEY);
  if (!list) localStorage.setItem(RESUME_OWNER_KEY, heir);
}

const UNMIXED_KEY = "harbor.resume.unmixed.v1";

/**
 * Once: takes other profiles' positions back out of the primary's list, where builds before
 * this one also wrote them. Such an entry is the very one in that profile's own list, saved at
 * the same moment; the primary's own last position takes its place, if it has one.
 */
export function unmixSharedResume(
  profiles: ReadonlyArray<{ id: string; isPrimary: boolean }>,
): void {
  try {
    if (localStorage.getItem(UNMIXED_KEY)) return;
    const primary = profiles.find((p) => p.isPrimary);
    if (!primary || isNuvioMode()) return;
    const mine = readAll(ownKey(primary.id));
    const shared = { ...readAll(KEY) };
    for (const { id } of profiles) {
      if (id === primary.id || !resumeStore(id).own) continue;
      for (const [at, theirs] of Object.entries(readAll(ownKey(id)))) {
        const entry = shared[at];
        if (!entry || entry.t !== theirs.t || entry.ms !== theirs.ms) continue;
        if (mine[at]) shared[at] = mine[at];
        else delete shared[at];
      }
    }
    writeAll(shared, KEY, true);
    localStorage.setItem(UNMIXED_KEY, "1");
  } catch {
    /* the next launch tries again */
  }
}

/** One synchronous episode scan reads its profile and storage snapshot once. */
export function createResumeReader(ownerId?: string) {
  const entries = { ...readAll(readKey(ownerId)) };
  return (id: string, season?: number, episode?: number): ReturnType<typeof readResumeEntry> => {
    const entry = entries[entryKey(id, season, episode)];
    return entry ? { ...entry } : null;
  };
}

export function readResumeSource(
  id: string,
  season?: number,
  episode?: number,
  ownerId?: string,
): ExternalCwSource | undefined {
  return readAll(readKey(ownerId))[entryKey(id, season, episode)]?.source;
}

export function clearAllNuvioResume(): void {
  try {
    const toRemove: string[] = [];
    for (let i = 0; i < localStorage.length; i++) {
      const key = localStorage.key(i);
      if (key && (key.startsWith("harbor.resume.private.v1.nuvio-") || key.includes(".nuvio-"))) {
        toRemove.push(key);
      }
    }
    for (const k of toRemove) {
      localStorage.removeItem(k);
      parsedResume.delete(k);
    }
  } catch {}
}

export function clearAllResumeForProfile(profileId?: string): void {
  try {
    for (const key of profileId ? playedKeys(profileId) : [KEY]) {
      localStorage.removeItem(key);
      parsedResume.delete(key);
    }
  } catch {}
}

export function clearResume(
  id: string,
  season?: number,
  episode?: number,
  ownerOrOptions?: string | { acknowledged?: boolean; ownerId?: string },
): void {
  const rawOwner = typeof ownerOrOptions === "string" ? ownerOrOptions : ownerOrOptions?.ownerId;
  const acknowledged = typeof ownerOrOptions === "object" && ownerOrOptions?.acknowledged === true;
  for (const key of resumeTargetKeys(rawOwner)) {
    const all = readAll(key);
    if (typeof season === "number" && typeof episode === "number") {
      delete all[entryKey(id, season, episode)];
    } else {
      delete all[id];
      const prefix = `${id}|`;
      for (const k of Object.keys(all)) {
        if (k.startsWith(prefix)) delete all[k];
      }
    }
    writeAll(all, key, acknowledged);
  }
}

/** Clear many cloud-resume rows with one write per storage key. */
export function clearResumeBatch(
  entries: Array<{ id: string; season?: number | null; episode?: number | null }>,
  ownerId?: string,
): void {
  if (entries.length === 0) return;
  for (const key of resumeTargetKeys(ownerId)) {
    const all = readAll(key);
    let touched = false;
    for (const { id, season, episode } of entries) {
      if (!id) continue;
      if (typeof season === "number" && typeof episode === "number") {
        const coordinate = entryKey(id, season, episode);
        if (!(coordinate in all)) continue;
        delete all[coordinate];
        touched = true;
        continue;
      }
      if (id in all) {
        delete all[id];
        touched = true;
      }
      const prefix = `${id}|`;
      for (const k of Object.keys(all)) {
        if (!k.startsWith(prefix)) continue;
        delete all[k];
        touched = true;
      }
    }
    if (touched) writeAll(all, key);
  }
}

export function lastPlayedEpisode(seriesId: string): {
  season: number;
  episode: number;
  ms: number;
  t: number;
  displaySeason?: number;
  pct?: number;
  source?: ExternalCwSource;
} | null {
  const all = readAll();
  const prefix = `${seriesId}|s`;
  let best: {
    season: number;
    episode: number;
    ms: number;
    t: number;
    displaySeason?: number;
    pct?: number;
    source?: ExternalCwSource;
  } | null = null;
  for (const [key, value] of Object.entries(all)) {
    if (!key.startsWith(prefix)) continue;
    const m = key.match(/\|s(\d+)e(\d+)$/);
    if (!m) continue;
    const season = parseInt(m[1], 10);
    const episode = parseInt(m[2], 10);
    if (season < 1 || episode < 1) continue;
    if (!best || value.t > best.t) {
      best = {
        season,
        episode,
        ms: value.ms,
        t: value.t,
        displaySeason: value.s,
        pct: value.pct,
        source: value.source,
      };
    }
  }
  return best;
}
