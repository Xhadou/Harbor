import { useCallback } from "react";
import type { Meta } from "@/lib/cinemeta";
import type { Episode } from "@/lib/providers/tmdb";
import { emitListToast } from "@/components/lists/list-toast";
import { t } from "@/lib/i18n";
import { requireMediaActionSuccess, setContextWatched } from "@/lib/media-context-actions";
import { clearResume } from "@/lib/resume";
import { airedOnly } from "../helpers";

/**
 * Marks a season through the same flow as the episode menu, so Trakt, Simkl, PublicMetaDB, Nuvio,
 * Stremio and the local watched state all get the same treatment. Marking leaves out unaired
 * episodes; unmarking covers the whole season.
 */
export async function setSeasonWatched(
  meta: Meta,
  enrichedEpisodes: Episode[],
  watched: boolean,
  imdbId?: string | null,
): Promise<void> {
  const season = (watched ? airedOnly(enrichedEpisodes, (ep) => ep.airDate) : enrichedEpisodes)
    .filter(
      (ep) =>
        Number.isInteger(ep.seasonNumber) &&
        ep.seasonNumber >= 0 &&
        Number.isInteger(ep.episodeNumber) &&
        ep.episodeNumber >= 1,
    )
    .map((ep) => ({ season: ep.seasonNumber, episode: ep.episodeNumber }));
  if (season.length === 0) return;
  try {
    const result = await setContextWatched(meta, watched, { imdbId, episodes: season });
    if (!watched && result.outcomes.some((o) => o.provider === "Harbor" && o.status === "updated"))
      for (const { season: s, episode } of season) clearResume(meta.id, s, episode);
    requireMediaActionSuccess(result);
  } catch (cause) {
    // A write already running for this title also lands here, so a click is never dropped silently.
    emitListToast(
      (cause instanceof Error ? t(cause.message) : t("The action could not be completed."))
        .split("\n")
        .join(" · "),
      "error",
    );
  }
}

export function useMarkSeason({
  meta,
  enrichedEpisodes,
  imdbId,
}: {
  meta: Meta;
  enrichedEpisodes: Episode[];
  imdbId?: string | null;
}): (watched: boolean) => void {
  return useCallback(
    (watched: boolean) => {
      void setSeasonWatched(meta, enrichedEpisodes, watched, imdbId);
    },
    [meta, enrichedEpisodes, imdbId],
  );
}
