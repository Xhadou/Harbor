/*
 * Where IMDb scores come from: OMDb, with the user's own key, and Harbor's service only as
 * the backup. This is the one module that reads the service's scores, so the backup can be
 * taken out here without touching the screens.
 */
import { addonOnlyMetadata } from "@/lib/metadata-policy";
import { harborImdbTitle, harborImdbTitleCached } from "./harbor-imdb";
import { omdbScores, omdbScoresCached, omdbScoresForList } from "./omdb";

export {
  harborImdbEpisodes as backupEpisodeScores,
  harborImdbEpisodesCached as backupEpisodeScoresCached,
  subscribeHarborImdbEpisodes as subscribeBackupEpisodeScores,
} from "./harbor-imdb";

function usable(value: string | undefined): number | null {
  const score = Number(value);
  return score > 0 && score <= 10 ? score : null;
}

/**
 * A title's IMDb score. `use` is "title" for a page the user opened; posters and lists,
 * which ask by the dozen, leave the last of OMDb's daily requests to those pages.
 */
export async function imdbTitleScore(
  omdbKey: string,
  tt: string,
  use: "title" | "list" = "list",
): Promise<number | null> {
  if (addonOnlyMetadata()) return null;
  const ask = use === "title" ? omdbScores : omdbScoresForList;
  return usable((await ask(omdbKey, tt))?.imdbRating) ?? harborImdbTitle(tt);
}

/** The same choice from what is already held, without asking anyone. */
export function imdbTitleScoreCached(tt: string): number | null {
  return usable(omdbScoresCached(tt)?.imdbRating) ?? harborImdbTitleCached(tt) ?? null;
}
