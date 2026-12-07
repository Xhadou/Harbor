import { buildAffinity } from "./affinity";
import { migrateDeviceTaste, onTasteProfileChange, tasteProfileId } from "./taste-scope";
import { freshAffinity, type DiscoverStore, type EventKind, type ProfileSnapshot } from "./types";

/** Before taste was kept per profile, one device-wide key held everyone's. */
const LEGACY_KEY = "harbor.discover.v1";
const KEY_PREFIX = "harbor.discover.v1.";
const MAX_EVENTS = 500;
const PERSIST_DEBOUNCE_MS = 5000;
const DUP_WINDOW_MS = 90_000;

let mem: DiscoverStore = load(tasteProfileId());
const subs = new Set<() => void>();
let persistTimer: number | null = null;
let affinityDirty = false;

function keyFor(profileId: string): string {
  return KEY_PREFIX + profileId;
}

function flushAffinity() {
  if (!affinityDirty) return;
  mem.affinity = buildAffinity(mem.events, Date.now());
  affinityDirty = false;
}

function load(profileId: string): DiscoverStore {
  migrateDeviceTaste([LEGACY_KEY], KEY_PREFIX);
  try {
    const raw = localStorage.getItem(keyFor(profileId));
    if (!raw) return { events: [], affinity: freshAffinity() };
    const parsed = JSON.parse(raw);
    return {
      events: Array.isArray(parsed.events) ? parsed.events : [],
      affinity: parsed.affinity ?? freshAffinity(),
    };
  } catch {
    return { events: [], affinity: freshAffinity() };
  }
}

function persistNow(profileId: string) {
  flushAffinity();
  const key = keyFor(profileId);
  try {
    localStorage.setItem(key, JSON.stringify(mem));
  } catch {
    mem = { ...mem, events: mem.events.slice(-Math.floor(MAX_EVENTS / 2)) };
    try {
      localStorage.setItem(key, JSON.stringify(mem));
    } catch {
      /* give up silently — we're on a constrained device */
    }
  }
}

function persistSoon() {
  if (persistTimer) clearTimeout(persistTimer);
  const profileId = tasteProfileId();
  persistTimer = window.setTimeout(() => {
    persistTimer = null;
    persistNow(profileId);
  }, PERSIST_DEBOUNCE_MS);
}

function notify() {
  subs.forEach((fn) => fn());
}

onTasteProfileChange((previous) => {
  // A pending write still belongs to the profile that made it.
  if (persistTimer) {
    clearTimeout(persistTimer);
    persistTimer = null;
    persistNow(previous);
  }
  mem = load(tasteProfileId());
  affinityDirty = false;
  notify();
});

export function trackEvent(id: string, kind: EventKind, meta?: ProfileSnapshot, ts?: number) {
  if (!id) return;
  const now = ts ?? Date.now();
  const recent = mem.events[mem.events.length - 1];
  if (recent && recent.id === id && recent.kind === kind && now - recent.ts < DUP_WINDOW_MS) {
    if (meta) recent.meta = meta;
  } else {
    mem.events.push({ id, kind, ts: now, meta });
    while (mem.events.length > MAX_EVENTS) mem.events.shift();
  }
  affinityDirty = true;
  persistSoon();
  notify();
}

export function getStore(): DiscoverStore {
  flushAffinity();
  return mem;
}

export function subscribe(fn: () => void): () => void {
  subs.add(fn);
  return () => {
    subs.delete(fn);
  };
}

export function clearStore() {
  if (persistTimer) {
    clearTimeout(persistTimer);
    persistTimer = null;
  }
  mem = { events: [], affinity: freshAffinity() };
  affinityDirty = false;
  try {
    localStorage.removeItem(keyFor(tasteProfileId()));
  } catch {
    /* ignore */
  }
  notify();
}
