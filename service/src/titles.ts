import { ratingOf } from "./imdb";
import { REQUEST_MS, Unreachable, ask, parsed } from "./outbound";
import {
  type Aired,
  type Airs,
  type Details,
  type Kind,
  LISTS,
  PAGE,
  type Title,
  WIDTHS,
  card,
  episodes,
  imdbOf,
  listKey,
  logoOf,
  page,
  picture,
} from "./title-shape";
import { read as tvdb } from "./tvdb";
import { CORS, type Env, HttpError, json } from "./util";

/**
 * Harbor's own answers to what the apps used to ask Cinemeta alone, in Cinemeta's format:
 * lists made once a day (scripts/refresh-titles.mjs), search and details from TMDB, and episodes
 * from TheTVDB. An app that gets anything but a 200 here asks Cinemeta instead, so an answer that
 * isn't whole is an error and never half a title.
 */
const TMDB = "https://api.themoviedb.org/3";
const CALL_MS = 8_000;
/** A connection dropped sooner than this is tried once more: a search makes 16 calls and needs all. */
const DROPPED_MS = 1_500;
const HOUR = 3600;
const DAY = 24 * HOUR;
/** Hits of one search. Each costs a call for its IMDb id, and the apps show a dozen. */
const HITS = 15;
/** A show with more episodes than this is left to Cinemeta. */
const EPISODE_PAGES = 8;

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

/** The answer kept from last time, or a new one; only a whole one is kept. */
async function kept(
  request: Request,
  seconds: number,
  make: (until: number) => Promise<Response>,
): Promise<Response> {
  const key = new Request(new URL(request.url).toString(), { method: "GET" });
  const hit = await caches.default.match(key);
  if (hit) return hit;
  const made = await make(Date.now() + REQUEST_MS);
  if (made.status >= 400) return made;
  made.headers.set("Cache-Control", `public, max-age=${seconds}`);
  await caches.default.put(key, made.clone());
  return made;
}

export async function titles(request: Request, env: Env, path: string): Promise<Response> {
  const said = decoded(path);
  const list = /^\/titles\/catalog\/(movie|series)\/top(?:\/(.+))?\.json$/.exec(said);
  if (list) {
    const kind = list[1] as Kind;
    // Words may hold "&" and "=": they are the whole rest.
    const words = /^search=(.*)$/s.exec(list[2] ?? "")?.[1];
    if (words !== undefined) return search(request, env, kind, words.trim());
    return catalog(request, env, kind, new Map((list[2] ?? "").split("&").map(pair)));
  }
  const one = /^\/titles\/meta\/(movie|series)\/(tt\d{5,10})\.json$/.exec(said);
  if (one) return kept(request, 6 * HOUR, (until) => details(env, one[1] as Kind, one[2]!, until));
  const art = /^\/titles\/art\/(poster|background|logo)\/(tt\d{5,10})$/.exec(said);
  if (art) return pictureOf(request, env, art[1] as keyof typeof WIDTHS, art[2]!);
  throw new HttpError(404, "not_found");
}

function decoded(path: string): string {
  try {
    return decodeURIComponent(path);
  } catch {
    throw new HttpError(400, "validation");
  }
}

function pair(part: string): [string, string] {
  const at = part.indexOf("=");
  return at < 0 ? [part, ""] : [part.slice(0, at), part.slice(at + 1)];
}

// ------------------------------------------------------------------ lists

async function catalog(
  request: Request,
  env: Env,
  kind: Kind,
  asked: Map<string, string>,
): Promise<Response> {
  const genre = asked.get("genre") || null;
  const skip = Number(asked.get("skip") || 0);
  if (!Number.isInteger(skip) || skip < 0) throw new HttpError(400, "validation");
  if (genre && !Object.hasOwn(LISTS[kind], genre)) return json({ metas: [] });
  return kept(request, 3 * HOUR, async () => {
    const first = Math.floor(skip / PAGE);
    const from = skip % PAGE;
    const keys = [listKey(kind, genre, first), listKey(kind, genre, first + (from ? 1 : 0))];
    const rows = await env.DB.prepare("SELECT key, body FROM rank_lists WHERE key IN (?, ?)")
      .bind(...keys)
      .all<{ key: string; body: string }>();
    const body = (key: string): string | undefined => rows.results.find((r) => r.key === key)?.body;
    // The lists were never made: that is a fault, not the end of one.
    if (skip === 0 && !body(keys[0]!)) throw new HttpError(503, "titles_unavailable");
    if (!from) return text(`{"metas":${body(keys[0]!) ?? "[]"}}`);
    const both = keys.flatMap((k) => JSON.parse(body(k) ?? "[]") as Title[]);
    return json({ metas: both.slice(from, from + PAGE) });
  });
}

const text = (body: string): Response =>
  new Response(body, { headers: { "Content-Type": "application/json", ...CORS } });

// ------------------------------------------------------------------ search

async function search(request: Request, env: Env, kind: Kind, words: string): Promise<Response> {
  if (!words) return json({ metas: [] });
  if (words.length > 120) throw new HttpError(400, "validation");
  const at = kind === "movie" ? "movie" : "tv";
  return kept(request, DAY, async (until) => {
    const found = await tmdb<{ results?: Array<Details & { genre_ids?: number[] }> }>(
      env,
      `/search/${at}`,
      { query: words, include_adult: "false" },
      until,
      DAY,
    );
    const hits = (found?.results ?? []).filter((h) => h.poster_path).slice(0, HITS);
    const metas = await Promise.all(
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
    return json({ metas: metas.filter(Boolean) });
  });
}

// ------------------------------------------------------------------ one title

type Found = { movie_results?: Details[]; tv_results?: Details[] };

/** TMDB's entry for an IMDb id, with its poster and picture; null when it has none of this kind. */
async function find(env: Env, tt: string, until: number): Promise<Found> {
  const params = { external_source: "imdb_id" };
  return (await tmdb<Found>(env, `/find/${tt}`, params, until, 30 * DAY)) ?? {};
}

async function details(env: Env, kind: Kind, tt: string, until: number): Promise<Response> {
  const at = kind === "movie" ? "movie" : "tv";
  const [found, rating] = await Promise.all([
    find(env, tt, until),
    ratingOf(env, tt).catch(() => null),
  ]);
  const id = (kind === "movie" ? found.movie_results : found.tv_results)?.[0]?.id;
  if (!id) return json({ meta: null });
  const params = {
    append_to_response: "external_ids,credits,images,videos",
    include_image_language: "en,null",
  };
  const d = await tmdb<Details>(env, `/${at}/${id}`, params, until, 6 * HOUR);
  if (!d || imdbOf(d) !== tt) return json({ meta: null });
  if (kind === "movie") return json({ meta: page(kind, d, rating, []) });
  const { airs, videos } = await episodesOf(env, tt, d.external_ids?.tvdb_id ?? null, until);
  // Without its episodes a show can't be watched: Cinemeta may know them.
  const meta = videos.length ? page(kind, d, rating, videos) : null;
  // TMDB often knows the last episode's length alone, and that one tends to be long.
  if (meta && airs.averageRuntime) meta.runtime = `${airs.averageRuntime} min`;
  return json({ meta });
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

/** Sends the app on to TMDB's picture. */
async function pictureOf(
  request: Request,
  env: Env,
  kind: keyof typeof WIDTHS,
  tt: string,
): Promise<Response> {
  return kept(request, 30 * DAY, async (until) => {
    const found = await find(env, tt, until);
    const film = found.movie_results?.[0];
    const d = film ?? found.tv_results?.[0];
    let path = kind === "poster" ? d?.poster_path : d?.backdrop_path;
    if (kind === "logo" && d) {
      const params = { include_image_language: "en,null" };
      const at = `/${film ? "movie" : "tv"}/${d.id}/images`;
      path = logoOf((await tmdb<Details["images"]>(env, at, params, until, 30 * DAY)) ?? undefined);
    }
    const to = picture(path, WIDTHS[kind]);
    if (!to) return json({ error: "not_found" }, 404);
    return new Response(null, { status: 302, headers: { Location: to, ...CORS } });
  });
}
