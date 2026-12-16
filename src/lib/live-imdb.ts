import { useEffect, useState } from "react";
import type { Meta } from "@/lib/cinemeta";
import { useTmdbImdbId } from "@/lib/providers/tmdb";
import { imdbTitleScore } from "@/lib/providers/imdb-scores";
import { useSettings } from "@/lib/settings";

export type LiveImdb = { value: string | undefined; isImdb: boolean };

export function useLiveImdbRating(meta: Meta): LiveImdb {
  const omdbKey = useSettings().settings.omdbKey;
  const resolved = useTmdbImdbId(meta.id);
  const tt = meta.id.startsWith("tt") ? meta.id : resolved;
  const [score, setScore] = useState<string | undefined>(undefined);
  useEffect(() => {
    setScore(undefined);
    if (!tt || !tt.startsWith("tt")) return;
    let cancelled = false;
    imdbTitleScore(omdbKey, tt)
      .then((r) => {
        if (!cancelled && r != null) setScore(r.toFixed(1));
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [tt, omdbKey]);
  if (score) return { value: score, isImdb: true };
  if (meta.imdbRating) return { value: meta.imdbRating, isImdb: meta.id.startsWith("tt") };
  return { value: undefined, isImdb: false };
}
