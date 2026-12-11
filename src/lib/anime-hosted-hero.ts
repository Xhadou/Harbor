import type { Meta } from "@/lib/cinemeta";

// The hosted anime hero came from a Harbor service that no longer runs. The last list saved on this
// device is still shown; otherwise the Anime page builds its own hero.
const CACHE_KEY = "harbor.anime.hero.hosted.v5";

export type HostedHeroItem = Meta & { source?: string };

type Cached = { t: number; items: HostedHeroItem[] };
let mem: Cached | null = null;

function readStored(): Cached | null {
  if (mem) return mem;
  try {
    const raw = localStorage.getItem(CACHE_KEY);
    if (!raw) return null;
    const c = JSON.parse(raw) as Cached;
    if (!c?.items?.length || typeof c.t !== "number") return null;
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
