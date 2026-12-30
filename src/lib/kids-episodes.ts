import type { Meta } from "@/lib/cinemeta";
import { releaseInstant } from "@/lib/episode-release-countdown";

export type KidsEpisode = { season: number; episode: number; name: string; still: string | null };

/** The episodes a title brings itself, for a profile without a TMDB key. Specials are left out. */
export function episodesFromMeta(meta: Meta | null, now = Date.now()): KidsEpisode[] {
  const out: KidsEpisode[] = [];
  for (const v of meta?.videos ?? []) {
    const episode = v.episode ?? v.number;
    if (!v.season || !episode) continue;
    const released = releaseInstant(v.released ?? v.firstAired);
    if (released > now) continue;
    out.push({
      season: v.season,
      episode,
      name: v.name || v.title || "",
      still: v.thumbnail ?? null,
    });
  }
  return out.sort((a, b) => a.season - b.season || a.episode - b.episode);
}
