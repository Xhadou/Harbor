import type { Meta } from "@/lib/cinemeta";

export type HeroFeed = "trending" | "trakt" | "simkl" | "classic";

// The hosted hero pool came from a Harbor service that no longer runs. Home keeps the hero it
// builds itself, as it did whenever that pool was unavailable.
export async function fetchHeroFeed(_source: HeroFeed): Promise<Meta[]> {
  return [];
}
