import { Unreachable, ask, parsed } from "./outbound";
import {
  type Aired,
  type Airs,
  type Details,
  type Kind,
  type Title,
  WIDTHS,
  card,
  episodes,
  imdbOf,
  logoOf,
  page,
  picture,
} from "./title-shape";
import { read as tvdb } from "./tvdb";
import { type Env, HttpError } from "./util";

/**
 * What titles.ts asks TMDB and TheTVDB: several calls one after the other, so it is best done near
 * them (near.ts). Nothing here reads the database, which is near the people instead.
 */
const TMDB = "https://api.themoviedb.org/3";
const CALL_MS = 8_000;
/** A connection dropped sooner than this is tried once more: a search makes 16 calls and needs all. */
const DROPPED_MS = 1_500;
const DAY = 24 * 3600;
/** Hits of one search. Each costs a call for its IMDb id, and the apps show a dozen. */
const HITS = 15;
/** A show with more episodes than this is left to Cinemeta. */
const EPISODE_PAGES = 8;

export type Art = keyof typeof WIDTHS;
export type Question =
  | { what: "search"; kind: Kind; words: string }
  | { what: "title"; kind: Kind; tt: string }
  | { what: "art"; art: Art; tt: string };
/** Cards for a search, a title without its rating, or a picture's address; null for what there isn't. */
export type Found = Title[] | Title | string | null;

/** `until`: when whoever asked has to have the answer (ms since the epoch). */
export function lookUp(env: Env, q: Question, until: number): Promise<Found> {
  if (q.what === "search") return search(env, q.kind, q.words, until);
  if (q.what === "title") return title(env, q.kind, q.tt, until);
  return art(env, q.art, q.tt, until);
}

const down = (): HttpError => new HttpError(502, "titles_unavailable");

/** One read of TMDB's; null for a title it doesn't have. `keep`: seconds Cloudflare may remember it. */
async function tmdb<T>(
  env: Env,
  path: string,
  params: Record<string, string>,
  until: number,
  keep: number,
): Promise<T | null> {
  if (!env.TMDB_KEY) throw new HttpError(503, "titles_unavailable");
  const q = new URLSearchParams({ ...params, api_key: env.TMDB_KEY });
  const init: RequestInit = { cf: { cacheTtlByStatus: { "200-299": keep, "300-599": 0 } } };
  try {
    const call = () => ask(env, `${TMDB}${path}?${q}`, init, CALL_MS, until);
    const began = Date.now();
    const r = await call().catch((e: unknown) => {
      if (e instanceof Unreachable && Date.now() - began < DROPPED_MS) return call();
      throw e;
    });
    if (r.status === 404) return null;
    const body = r.ok ? parsed<T>(r) : null;
    if (!body) throw down();
    return body;
  } catch (e) {
    if (e instanceof Unreachable) throw down();
    throw e;
  }
}

async function search(env: Env, kind: Kind, words: string, until: number): Promise<Title[]> {
  const at = kind === "movie" ? "movie" : "tv";
  const found = await tmdb<{ results?: Array<Details & { genre_ids?: number[] }> }>(
    env,
    `/search/${at}`,
    { query: words, include_adult: "false" },
    until,
    DAY,
  );
  const hits = (found?.results ?? []).filter((h) => h.poster_path).slice(0, HITS);
  const cards = await Promise.all(
    hits.map(async (h) => {
      const ids = await tmdb<NonNullable<Details["external_ids"]>>(
        env,
        `/${at}/${h.id}/external_ids`,
        {},
        until,
        30 * DAY,
      );
      const genres = (h.genre_ids ?? []).map((id) => ({ id }));
      const c = card(kind, { ...h, genres, external_ids: ids ?? {} });
      // A hit doesn't say whether the show goes on, so only its first year stands there.
      const year = (h.release_date ?? h.first_air_date)?.slice(0, 4) || undefined;
      return c && { ...c, releaseInfo: year, year };
    }),
  );
  return cards.filter((c): c is NonNullable<typeof c> => c !== null);
}

type Entry = { movie_results?: Details[]; tv_results?: Details[] };

/** TMDB's entry for an IMDb id, with its poster and picture; null when it has none of this kind. */
async function find(env: Env, tt: string, until: number): Promise<Entry> {
  const params = { external_source: "imdb_id" };
  return (await tmdb<Entry>(env, `/find/${tt}`, params, until, 30 * DAY)) ?? {};
}

async function title(env: Env, kind: Kind, tt: string, until: number): Promise<Title | null> {
  const at = kind === "movie" ? "movie" : "tv";
  const found = await find(env, tt, until);
  const id = (kind === "movie" ? found.movie_results : found.tv_results)?.[0]?.id;
  if (!id) return null;
  const params = {
    append_to_response: "external_ids,credits,images,videos",
    include_image_language: "en,null",
  };
  const d = await tmdb<Details>(env, `/${at}/${id}`, params, until, DAY / 4);
  if (!d || imdbOf(d) !== tt) return null;
  if (kind === "movie") return page(kind, d, []);
  const { airs, videos } = await episodesOf(env, tt, d.external_ids?.tvdb_id ?? null, until);
  // Without its episodes a show can't be watched: Cinemeta may know them.
  const meta = videos.length ? page(kind, d, videos) : null;
  // TMDB often knows the last episode's length alone, and that one tends to be long.
  if (meta && airs.averageRuntime) meta.runtime = `${airs.averageRuntime} min`;
  return meta;
}

async function episodesOf(
  env: Env,
  tt: string,
  tvdbId: number | null,
  until: number,
): Promise<{ airs: Airs; videos: Array<Record<string, unknown>> }> {
  if (!tvdbId) return { airs: {}, videos: [] };
  type Page = { data?: { episodes?: Aired[] }; links?: { next?: string | number | null } };
  const list = (n: number) =>
    tvdb<Page>(env, `/series/${tvdbId}/episodes/default/eng?page=${n}`, until);
  const [show, first] = await Promise.all([
    tvdb<{ data?: Airs }>(env, `/series/${tvdbId}/extended?short=true`, until),
    list(0),
  ]);
  const all = [...(first?.data?.episodes ?? [])];
  let more = first?.links?.next != null;
  for (let n = 1; more; n += 1) {
    if (n === EPISODE_PAGES) return { airs: {}, videos: [] };
    const next = await list(n);
    all.push(...(next?.data?.episodes ?? []));
    more = next?.links?.next != null;
  }
  const airs = show?.data ?? {};
  return { airs, videos: episodes(tt, all, airs) };
}

async function art(env: Env, kind: Art, tt: string, until: number): Promise<string | null> {
  const found = await find(env, tt, until);
  const film = found.movie_results?.[0];
  const d = film ?? found.tv_results?.[0];
  let path = kind === "poster" ? d?.poster_path : d?.backdrop_path;
  if (kind === "logo" && d) {
    const params = { include_image_language: "en,null" };
    const at = `/${film ? "movie" : "tv"}/${d.id}/images`;
    path = logoOf((await tmdb<Details["images"]>(env, at, params, until, 30 * DAY)) ?? undefined);
  }
  return picture(path, WIDTHS[kind]) ?? null;
}
