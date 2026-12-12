import type { Meta } from "@/lib/cinemeta";

// The hosted anime hero came from a Harbor service that no longer runs. The last list saved on this
// device is shown for a week, then ignored so it cannot go stale; the Anime page builds its own hero.
const CACHE_KEY = "harbor.anime.hero.hosted.v5";
const MAX_AGE_MS = 7 * 24 * 60 * 60 * 1000;

export type HostedHeroItem = Meta & { source?: string };

type Cached = { t: number; items: HostedHeroItem[] };
let mem: Cached | null = null;

function readStored(): Cached | null {
  if (mem) return mem;
  try {
    const raw = localStorage.getItem(CACHE_KEY);
    if (!raw) return null;
    const c = JSON.parse(raw) as Cached;
    if (!c?.items?.length || typeof c.t !== "number" || Date.now() - c.t > MAX_AGE_MS) return null;
    mem = c;
    return c;
  } catch {
    return null;
  }
}

export function peekHostedHero(): HostedHeroItem[] | null {
  return readStored()?.items ?? null;
}

export async function fetchHostedHero(): Promise<HostedHeroItem[] | null> {
  return peekHostedHero();
}
