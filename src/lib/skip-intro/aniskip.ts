import { safeFetch as fetch } from "@/lib/safe-fetch";
import type { SkipSegment } from "./types";
import { getLocalCache } from "@/lib/simkl/activities";
import { createCooldowns } from "./cooldown";
import { warnProviderFailure } from "./provider-log";

const LOCAL_STORAGE_KEY = "harbor.kitsu-to-mal.cache.v1";
let kitsuToMalCache: Record<number, number | null> = {};

if (typeof window !== "undefined" && typeof localStorage !== "undefined") {
  try {
    const raw = localStorage.getItem(LOCAL_STORAGE_KEY);
    if (raw) kitsuToMalCache = JSON.parse(raw);
  } catch (e) {
    console.error("Failed to load kitsu-to-mal cache", e);
  }
}

let writeTimeout: number | null = null;
function scheduleCacheWrite() {
  if (typeof window === "undefined" || typeof localStorage === "undefined") return;
  if (writeTimeout !== null) return;
  writeTimeout = window.setTimeout(() => {
    writeTimeout = null;
    try {
      localStorage.setItem(LOCAL_STORAGE_KEY, JSON.stringify(kitsuToMalCache));
    } catch (e) {
      console.error("Failed to write kitsu-to-mal cache", e);
    }
  }, 1000);
}

type AniSkipResult = {
  interval?: { startTime?: number; endTime?: number };
  skipType?: string;
  episodeLength?: number;
};

// AniSkip matches a submission whose episode length is within about 20 s of the one asked
// (measured 2026-12-16); 19 s keeps a prefetched answer inside what playback would get.
const PREFETCH_LENGTH_FIT_SEC = 19;

const resultCache = new Map<string, AniSkipResult[]>();
const inflight = new Map<string, Promise<AniSkipResult[] | null>>();
const cooldowns = createCooldowns();

export async function kitsuToMal(kitsuId: number): Promise<number | null> {
  if (kitsuId in kitsuToMalCache) return kitsuToMalCache[kitsuId];

  try {
    const simklCache = getLocalCache();
    if (simklCache) {
      const simklId = simklCache.kitsuToSimkl[String(kitsuId)];
      if (simklId != null) {
        const malEntry = Object.entries(simklCache.malToSimkl).find(([, sid]) => sid === simklId);
        if (malEntry) {
          const malId = parseInt(malEntry[0], 10);
          if (Number.isFinite(malId)) {
            kitsuToMalCache[kitsuId] = malId;
            scheduleCacheWrite();
            return malId;
          }
        }
      }
    }
  } catch (e) {
    console.error("Failed to resolve Kitsu ID via SIMKL mappings", e);
  }

  try {
    const res = await fetch(`https://kitsu.io/api/edge/anime/${kitsuId}/mappings`);
    if (!res.ok) {
      kitsuToMalCache[kitsuId] = null;
      scheduleCacheWrite();
      return null;
    }
    const json = (await res.json()) as {
      data?: Array<{ attributes?: { externalSite?: string; externalId?: string } }>;
    };
    const mal = json.data?.find((d) => d.attributes?.externalSite === "myanimelist/anime");
    const id = mal?.attributes?.externalId ? parseInt(mal.attributes.externalId, 10) : null;
    const out = Number.isFinite(id) ? (id as number) : null;
    kitsuToMalCache[kitsuId] = out;
    scheduleCacheWrite();
    return out;
  } catch {
    kitsuToMalCache[kitsuId] = null;
    scheduleCacheWrite();
    return null;
  }
}

function requestResults(
  malId: number,
  episode: number,
  lengthSec: number,
): Promise<AniSkipResult[] | null> {
  const key = `${malId}:${episode}:${lengthSec}`;
  const hit = resultCache.get(key);
  if (hit) return Promise.resolve(hit);
  if (cooldowns.active(key)) return Promise.resolve(null);
  const pending = inflight.get(key);
  if (pending) return pending;
  const p = (async () => {
    const params = new URLSearchParams();
    for (const t of ["op", "ed", "mixed-op", "mixed-ed", "recap"]) params.append("types", t);
    params.set("episodeLength", String(lengthSec));
    const url = `https://api.aniskip.com/v2/skip-times/${malId}/${episode}?${params.toString()}`;
    const res = await fetch(url);
    if (!res.ok) {
      if (res.status === 404) {
        resultCache.set(key, []);
        return [];
      }
      cooldowns.fail(key, res);
      warnProviderFailure("aniskip", res.status, key);
      return null;
    }
    const json = (await res.json()) as { found?: boolean; results?: AniSkipResult[] };
    const results = json.found && json.results ? json.results : [];
    resultCache.set(key, results);
    return results;
  })()
    .catch(() => null)
    .finally(() => {
      inflight.delete(key);
    });
  inflight.set(key, p);
  return p;
}

function toSegments(results: AniSkipResult[]): SkipSegment[] {
  const segments: SkipSegment[] = [];
  for (const r of results) {
    const start = r.interval?.startTime;
    const end = r.interval?.endTime;
    const t = r.skipType ?? "";
    if (typeof start !== "number" || typeof end !== "number" || end <= start) continue;
    const kind: SkipSegment["kind"] =
      t === "ed" || t === "mixed-ed" ? "outro" : t === "recap" ? "recap" : "intro";
    segments.push({ kind, startSec: start, endSec: end, source: "aniskip" });
  }
  return segments.sort((a, b) => a.startSec - b.startSec);
}

/**
 * Prefetch asks with length 0, which returns the best timing of each type whatever its
 * length. Playback takes that answer when every timing in it was submitted for a file of
 * this length; otherwise a better match may exist, so it asks with the length.
 */
export async function fetchAniSkipSegments(
  malId: number,
  episode: number,
  episodeLengthSec = 0,
): Promise<SkipSegment[]> {
  const lengthSec = Math.round(episodeLengthSec);
  if (lengthSec > 0 && !resultCache.has(`${malId}:${episode}:${lengthSec}`)) {
    const anyLength = `${malId}:${episode}:0`;
    const warm = resultCache.get(anyLength) ?? (await inflight.get(anyLength));
    const fits = warm?.every(
      (r) =>
        typeof r.episodeLength === "number" &&
        Math.abs(r.episodeLength - lengthSec) <= PREFETCH_LENGTH_FIT_SEC,
    );
    if (warm && fits) return toSegments(warm);
  }
  const results = await requestResults(malId, episode, lengthSec);
  return results ? toSegments(results) : [];
}
