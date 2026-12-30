import type { UiLanguage } from "@/lib/i18n";
import type { StandardRail } from "./rails-config";

type Say = (key: string, vars?: Record<string, string | number>) => string;

/** A genre's rows in words the app has. The genre stands where no language has to bend it. */
const SAID: Record<string, string> = {
  trending: "Trending in {name}",
  top: "Top Rated {genre}",
  recent: "New in {genre}",
  gems: "Hidden Gems: {name}",
};

const COMPANIONS: Record<string, { movie: string; tv: string }> = {
  "companion-top": { movie: "Top Rated Movies: {name}", tv: "Top Rated {genre} Series" },
  "companion-recent": { movie: "New Movies: {name}", tv: "New {genre} Series" },
};

/** Said as "From the 90s: Horror". */
const PARTS: Record<string, string> = {
  documentaries: "Documentaries",
  "decade-2010s": "From the 2010s",
  "decade-2000s": "From the 2000s",
  "decade-90s": "From the 90s",
  "decade-80s": "From the 80s",
  "decade-70s": "From the 70s",
  "decade-60s": "From the 60s",
  "decade-50s": "From the 50s",
  "decade-pre50": "Before 1950",
  international: "International",
};

const TRENDING = { movie: "Trending movies", tv: "Trending Series" };

/** Every word a heading is put together from; the tables of all languages have them. */
export const RAIL_WORDS = [
  ...Object.values(SAID),
  ...Object.values(COMPANIONS).flatMap((c) => [c.movie, c.tv]),
  ...Object.values(PARTS),
  ...Object.values(TRENDING),
  "{what}: {name}",
];

const COUNTRIES: Record<string, string> = { japanese: "JP", korean: "KR" };

/** The heading of a row on the page of `genre`, in the person's language. */
export function genreRailTitle(
  rail: Pick<StandardRail, "id" | "title" | "mediaType">,
  genre: string,
  t: Say,
  lang: UiLanguage,
): string {
  const whole = t(rail.title);
  if (lang === "en" || whole !== rail.title) return whole;
  const name = t(genre);
  const media = rail.mediaType ?? "movie";
  const key = SAID[rail.id] ?? COMPANIONS[rail.id]?.[media];
  if (key) return t(key, { name, genre: name });
  const country = COUNTRIES[rail.id];
  const what = country
    ? new Intl.DisplayNames([lang], { type: "region" }).of(country)
    : t(rail.id === "companion-trending" ? TRENDING[media] : (PARTS[rail.id] ?? ""));
  return what ? t("{what}: {name}", { what, name }) : whole;
}
