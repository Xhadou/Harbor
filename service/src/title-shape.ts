/**
 * A title as Cinemeta describes one, made from what TMDB, TheTVDB and IMDb say of it. The apps read
 * both with the same code, so the names of the fields are Cinemeta's. No network here: the service
 * (titles.ts) and the daily job (scripts/refresh-titles.mjs) share it.
 */
export type Kind = "movie" | "series";

type Named = { name?: string | null };
type Crew = Named & { job?: string; department?: string };
type Picture = { file_path?: string | null; iso_639_1?: string | null; vote_average?: number };
type Clip = { site?: string; type?: string; key?: string; name?: string; official?: boolean };

/** TMDB's details with `external_ids,credits,images,videos` appended. */
export type Details = {
  id: number;
  title?: string;
  name?: string;
  overview?: string | null;
  poster_path?: string | null;
  backdrop_path?: string | null;
  release_date?: string | null;
  first_air_date?: string | null;
  last_air_date?: string | null;
  status?: string | null;
  runtime?: number | null;
  episode_run_time?: number[];
  last_episode_to_air?: { runtime?: number | null } | null;
  genres?: Array<{ id: number }>;
  production_countries?: Named[];
  created_by?: Named[];
  imdb_id?: string | null;
  external_ids?: { imdb_id?: string | null; tvdb_id?: number | null };
  credits?: { cast?: Named[]; crew?: Crew[] };
  images?: { logos?: Picture[] };
  videos?: { results?: Clip[] };
};

export type Title = Record<string, unknown> & { id: string; type: Kind; genres: string[] };

/** TMDB's genres by the names Cinemeta has for them, which the apps know by heart. */
const GENRES: Record<number, string[]> = {
  28: ["Action"],
  12: ["Adventure"],
  16: ["Animation"],
  35: ["Comedy"],
  80: ["Crime"],
  99: ["Documentary"],
  18: ["Drama"],
  10751: ["Family"],
  14: ["Fantasy"],
  36: ["History"],
  27: ["Horror"],
  10402: ["Music"],
  9648: ["Mystery"],
  10749: ["Romance"],
  878: ["Sci-Fi"],
  53: ["Thriller"],
  10752: ["War"],
  37: ["Western"],
  10759: ["Action", "Adventure"],
  10762: ["Family"],
  10763: ["News"],
  10764: ["Reality-TV"],
  10765: ["Sci-Fi", "Fantasy"],
  10767: ["Talk-Show"],
  10768: ["War"],
};

export const genresOf = (ids: number[]): string[] => [
  ...new Set(ids.flatMap((id) => GENRES[id] ?? [])),
];

export const picture = (path: string | null | undefined, width: string): string | undefined =>
  path ? `https://image.tmdb.org/t/p/${width}${path}` : undefined;

export const WIDTHS = { poster: "w500", background: "w1280", logo: "w500" } as const;

/** The best lettering: English first, then the one without a language. An SVG has no sizes. */
export function logoOf(images: { logos?: Picture[] } | undefined): string | null {
  const rank = (p: Picture): number => (p.iso_639_1 === "en" ? 2 : p.iso_639_1 ? 0 : 1);
  const best = (images?.logos ?? [])
    .filter((p) => p.file_path && !p.file_path.endsWith(".svg"))
    .sort((a, b) => rank(b) - rank(a) || (b.vote_average ?? 0) - (a.vote_average ?? 0))[0];
  return best?.file_path ?? null;
}

export const imdbOf = (d: Details): string | null => {
  const id = d.imdb_id || d.external_ids?.imdb_id || "";
  return /^tt\d{5,10}$/.test(id) ? id : null;
};

const OVER = new Set(["Ended", "Canceled", "Cancelled"]);

/** "1994", "2008–2013", or "2016–" for a show that goes on. */
function years(kind: Kind, d: Details): string | undefined {
  const from = (kind === "movie" ? d.release_date : d.first_air_date)?.slice(0, 4);
  if (!from) return undefined;
  if (kind === "movie") return from;
  if (!OVER.has(d.status ?? "")) return `${from}–`;
  const to = d.last_air_date?.slice(0, 4);
  return to && to !== from ? `${from}–${to}` : from;
}

const names = (list: Named[] | undefined, most: number): string[] =>
  [...new Set((list ?? []).flatMap((p) => (p.name ? [p.name] : [])))].slice(0, most);

/** What a row, a search and a title's page all show. Null without a name or an IMDb id. */
export function card(kind: Kind, d: Details, rating?: number | null): Title | null {
  const id = imdbOf(d);
  const name = d.title ?? d.name;
  if (!id || !name) return null;
  const genres = genresOf((d.genres ?? []).map((g) => g.id));
  const day = kind === "movie" ? d.release_date : d.first_air_date;
  const minutes =
    kind === "movie" ? d.runtime : (d.episode_run_time?.[0] ?? d.last_episode_to_air?.runtime);
  return {
    id,
    imdb_id: id,
    moviedb_id: d.id,
    type: kind,
    name,
    description: d.overview || undefined,
    poster: picture(d.poster_path, WIDTHS.poster),
    background: picture(d.backdrop_path, WIDTHS.background),
    logo: picture(logoOf(d.images), WIDTHS.logo),
    genres,
    genre: genres,
    releaseInfo: years(kind, d),
    year: years(kind, d),
    released: day ? `${day}T00:00:00.000Z` : undefined,
    runtime: minutes ? `${minutes} min` : undefined,
    imdbRating: rating ? rating.toFixed(1) : undefined,
    cast: names(d.credits?.cast, 4),
  };
}

// ------------------------------------------------------------------ a title's page

export type Aired = {
  id?: number;
  name?: string | null;
  overview?: string | null;
  aired?: string | null;
  image?: string | null;
  seasonNumber?: number;
  number?: number;
};

/**
 * Hours a country's evening is behind UTC. Fixed the year round, as Cinemeta has it: an episode is
 * then never said to be out before it is.
 */
const BEHIND: Record<string, number> = {
  usa: 8,
  can: 8,
  bra: 3,
  arg: 3,
  mex: 6,
  gbr: 0,
  irl: 0,
  prt: 0,
  deu: -1,
  fra: -1,
  ita: -1,
  esp: -1,
  nld: -1,
  bel: -1,
  swe: -1,
  nor: -1,
  dnk: -1,
  pol: -1,
  che: -1,
  aut: -1,
  tur: -3,
  rus: -3,
  ind: -5.5,
  tha: -7,
  chn: -8,
  twn: -8,
  jpn: -9,
  kor: -9,
  aus: -10,
};

export type Airs = {
  airsTime?: string | null;
  originalCountry?: string | null;
  averageRuntime?: number | null;
};

/** When a day's episode is out. Without a time or a known country it is out as the day begins. */
export function airedAt(day: string, airs: Airs): string | undefined {
  const midnight = Date.parse(`${day}T00:00:00.000Z`);
  if (Number.isNaN(midnight)) return undefined;
  const clock = /^(\d{1,2}):(\d{2})$/.exec(airs.airsTime ?? "");
  const behind = BEHIND[airs.originalCountry ?? ""];
  if (!clock || behind === undefined) return new Date(midnight).toISOString();
  const minutes = Number(clock[1]) * 60 + Number(clock[2]) + behind * 60;
  return new Date(midnight + minutes * 60_000).toISOString();
}

const still = (image: string | null | undefined): string | undefined =>
  image ? new URL(image, "https://artworks.thetvdb.com").href : undefined;

/** Every episode with TheTVDB's numbers, which are what add-ons and saved places go by. */
export function episodes(show: string, list: Aired[], airs: Airs): Array<Record<string, unknown>> {
  return list
    .filter((e) => e.seasonNumber != null && e.number != null)
    .map((e) => {
      const released = e.aired ? airedAt(e.aired, airs) : undefined;
      return {
        id: `${show}:${e.seasonNumber}:${e.number}`,
        name: e.name || `Episode ${e.number}`,
        season: e.seasonNumber,
        episode: e.number,
        number: e.number,
        tvdb_id: e.id,
        overview: e.overview || undefined,
        description: e.overview || undefined,
        thumbnail: still(e.image),
        released,
        firstAired: released,
      };
    });
}

/** The trailers on YouTube, the official ones first. */
function trailers(d: Details): Clip[] {
  return (d.videos?.results ?? [])
    .filter((v) => v.site === "YouTube" && v.type === "Trailer" && v.key)
    .sort((a, b) => Number(b.official ?? false) - Number(a.official ?? false))
    .slice(0, 5);
}

export function page(kind: Kind, d: Details, videos: Array<Record<string, unknown>>): Title | null {
  const c = card(kind, d);
  if (!c) return null;
  const crew = d.credits?.crew ?? [];
  const director = names(
    crew.filter((p) => p.job === "Director"),
    4,
  );
  const writer =
    kind === "series"
      ? names(d.created_by, 4)
      : names(
          crew.filter((p) => p.department === "Writing"),
          4,
        );
  const clips = trailers(d);
  const cast = c.cast as string[];
  const link = (category: string) => (name: string) => ({
    name,
    category,
    url: `stremio:///search?search=${encodeURIComponent(name)}`,
  });
  return {
    ...c,
    tvdb_id: d.external_ids?.tvdb_id ?? undefined,
    director,
    writer,
    country: names(d.production_countries, 5).join(", ") || undefined,
    status: d.status ?? undefined,
    trailers: clips.map((v) => ({ source: v.key, type: "Trailer" })),
    trailerStreams: clips.map((v) => ({ title: v.name || c.name, ytId: v.key })),
    links: [
      ...cast.map(link("Cast")),
      ...writer.map(link("Writers")),
      ...director.map(link("Directors")),
    ],
    videos,
    behaviorHints: {
      defaultVideoId: kind === "movie" ? c.id : null,
      hasScheduledVideos: kind === "series" && !OVER.has(d.status ?? ""),
    },
  };
}

/** A title's page with IMDb's rating, which isn't TMDB's to give. */
export function rated(meta: Title, rating: number | null): Title {
  if (!rating) return meta;
  const imdbRating = rating.toFixed(1);
  const imdb = { name: imdbRating, category: "imdb", url: `https://imdb.com/title/${meta.id}` };
  return { ...meta, imdbRating, links: [imdb, ...((meta.links as unknown[]) ?? [])] };
}

// ------------------------------------------------------------------ lists

/** The lists there are. `keyword`: TMDB has no such genre, so it goes by what a title is about. */
export const LISTS: Record<Kind, Record<string, { genre?: number; keyword?: string }>> = {
  movie: {
    Action: { genre: 28 },
    Adventure: { genre: 12 },
    Animation: { genre: 16 },
    Biography: { keyword: "biography" },
    Comedy: { genre: 35 },
    Crime: { genre: 80 },
    Documentary: { genre: 99 },
    Drama: { genre: 18 },
    Family: { genre: 10751 },
    Fantasy: { genre: 14 },
    History: { genre: 36 },
    Horror: { genre: 27 },
    Mystery: { genre: 9648 },
    Romance: { genre: 10749 },
    "Sci-Fi": { genre: 878 },
    Sport: { keyword: "sports" },
    Thriller: { genre: 53 },
    War: { genre: 10752 },
    Western: { genre: 37 },
  },
  series: {
    Action: { genre: 10759 },
    Adventure: { genre: 10759 },
    Animation: { genre: 16 },
    Biography: { keyword: "biography" },
    Comedy: { genre: 35 },
    Crime: { genre: 80 },
    Documentary: { genre: 99 },
    Drama: { genre: 18 },
    Family: { genre: 10751 },
    Fantasy: { genre: 10765 },
    History: { keyword: "historical" },
    Horror: { keyword: "horror" },
    Mystery: { genre: 9648 },
    Romance: { keyword: "romance" },
    "Sci-Fi": { genre: 10765 },
    Sport: { keyword: "sports" },
    Thriller: { keyword: "thriller" },
    War: { genre: 10768 },
    Western: { genre: 37 },
    "Reality-TV": { genre: 10764 },
    "Talk-Show": { genre: 10767 },
    "Game-Show": { keyword: "game show" },
  },
};
/** Titles in one answer, as many as Cinemeta gives. */
export const PAGE = 100;

/** Where a list's page is kept. `genre` null is the list of everything. */
export const listKey = (kind: Kind, genre: string | null, page: number): string =>
  `titles/${kind}/${genre ?? "top"}/${page}`;
