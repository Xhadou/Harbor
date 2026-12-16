import { useEffect, useState } from "react";
import { meta as fetchCinemetaMeta, narrowMediaType, type Meta } from "@/lib/cinemeta";
import { useOmdbScores } from "@/lib/providers/omdb";
import { imdbTitleScore } from "@/lib/providers/imdb-scores";
import { useSettings } from "@/lib/settings";

export function useImdbRating(meta: Meta, resolvedImdb?: string | null): string | undefined {
  const omdbKey = useSettings().settings.omdbKey;
  const omdb = useOmdbScores(resolvedImdb ?? undefined);
  const [cinemetaRating, setCinemetaRating] = useState<string | undefined>(undefined);
  const [lookedUp, setLookedUp] = useState<string | undefined>(undefined);
  const isImdbId = meta.id.startsWith("tt");
  useEffect(() => {
    setCinemetaRating(undefined);
    if (isImdbId || !resolvedImdb || !resolvedImdb.startsWith("tt")) return;
    let cancelled = false;
    fetchCinemetaMeta(narrowMediaType(meta.type), resolvedImdb)
      .then((full) => {
        if (!cancelled && full?.imdbRating) setCinemetaRating(full.imdbRating);
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [isImdbId, resolvedImdb, meta.type]);
  useEffect(() => {
    setLookedUp(undefined);
    const tt = isImdbId ? meta.id : resolvedImdb;
    if (!tt || !tt.startsWith("tt")) return;
    let cancelled = false;
    imdbTitleScore(omdbKey, tt)
      .then((r) => {
        if (!cancelled && r != null) setLookedUp(r.toFixed(1));
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [isImdbId, meta.id, resolvedImdb, omdbKey]);
  return omdb?.imdbRating ?? lookedUp ?? cinemetaRating ?? (isImdbId ? meta.imdbRating : undefined);
}
