import { fetchWatchedKeySet } from "@/lib/trakt/history";
import { fetchWatchedHistory } from "@/lib/simkl/history";
import { onTasteProfileChange, tasteKey, tasteProfileId } from "@/lib/discover/taste-scope";

/**
 * What Trakt and Simkl say was watched, per profile: each profile may use its own sign-ins.
 * The device-wide key held one copy for everyone before that.
 */
const KEY_PREFIX = "harbor.feed.external-watched.v1.";
const DEVICE_KEY = "harbor.feed.external-watched.v1";

let cache: Set<string> | null = null;
let cacheProfileId = "";
let inflight: Promise<void> | null = null;
let inflightProfileId = "";
const listeners = new Set<() => void>();

onTasteProfileChange(() => {
  cache = null;
  listeners.forEach((l) => l());
});

function load(): Set<string> {
  const profileId = tasteProfileId();
  if (cache && cacheProfileId === profileId) return cache;
  cacheProfileId = profileId;
  try {
    const raw = localStorage.getItem(tasteKey(KEY_PREFIX, [DEVICE_KEY]));
    cache = new Set<string>(raw ? (JSON.parse(raw) as string[]) : []);
  } catch {
    cache = new Set<string>();
  }
  return cache;
}

export function externalWatchedIds(): Set<string> {
  return load();
}

export function subscribeExternalWatched(fn: () => void): () => void {
  listeners.add(fn);
  return () => listeners.delete(fn);
}

function addImdb(out: Set<string>, id?: string | null) {
  if (id && id.startsWith("tt")) out.add(id);
}
function addMovie(out: Set<string>, id?: number | string | null) {
  if (id != null && id !== "") out.add(`tmdb:movie:${id}`);
}
function addTv(out: Set<string>, id?: number | string | null) {
  if (id != null && id !== "") out.add(`tmdb:tv:${id}`);
}

function fromTrakt(out: Set<string>, keys: Set<string>) {
  for (const key of keys) {
    const parts = key.split(":");
    const movie = parts.length === 2;
    if (parts[0] === "imdb") addImdb(out, parts[1]);
    else if (parts[0] === "tmdb") (movie ? addMovie : addTv)(out, parts[1]);
  }
}

export async function prewarmExternalWatched(): Promise<void> {
  const profileId = tasteProfileId();
  if (inflight && inflightProfileId === profileId) return inflight;
  inflightProfileId = profileId;
  const run = (async () => {
    const [traktKeys, simkl] = await Promise.all([
      fetchWatchedKeySet().catch(() => new Set<string>()),
      fetchWatchedHistory(400).catch(() => []),
    ]);
    // The profile changed while this ran: its sign-ins weren't the ones asked.
    if (tasteProfileId() !== profileId) return;
    const out = new Set<string>(load());
    fromTrakt(out, traktKeys);
    for (const it of simkl) {
      addImdb(out, it.imdb);
      addImdb(out, it.showImdb);
      if (it.type === "movie") addMovie(out, it.tmdb);
      addTv(out, it.showTmdb);
    }
    cache = out;
    try {
      localStorage.setItem(KEY_PREFIX + profileId, JSON.stringify([...out]));
    } catch {}
    listeners.forEach((l) => l());
  })().finally(() => {
    if (inflight === run) inflight = null;
  });
  inflight = run;
  return run;
}
