import { useEffect, useState } from "react";
import { useSettings } from "@/lib/settings";
import { omdbScores, type OmdbScores } from "@/lib/providers/omdb";
import { useMdblistScores } from "@/lib/providers/mdblist";
import { imdbTitleScore } from "@/lib/providers/imdb-scores";

export function useModalRatings(imdbId: string | null, mediaType: "movie" | "show") {
  const { settings } = useSettings();
  const [scores, setScores] = useState<OmdbScores | null>(null);
  const [lookedUpImdb, setLookedUpImdb] = useState<string | null>(null);
  const mdblist = useMdblistScores(settings.mdblistKey, imdbId, mediaType);

  useEffect(() => {
    if (!imdbId || !settings.omdbKey) {
      setScores(null);
      return;
    }
    let cancelled = false;
    setScores(null);
    omdbScores(settings.omdbKey, imdbId)
      .then((s) => {
        if (!cancelled) setScores(s);
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [imdbId, settings.omdbKey]);

  useEffect(() => {
    if (!imdbId?.startsWith("tt")) {
      setLookedUpImdb(null);
      return;
    }
    let cancelled = false;
    setLookedUpImdb(null);
    imdbTitleScore(settings.omdbKey, imdbId, "title")
      .then((r) => {
        if (!cancelled && r != null) setLookedUpImdb(r.toFixed(1));
      })
      .catch(() => {});
    return () => {
      cancelled = true;
    };
  }, [imdbId, settings.omdbKey]);

  return { scores, mdblist, lookedUpImdb };
}
