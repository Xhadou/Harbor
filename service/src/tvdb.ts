import { type Answer, REQUEST_MS, Unreachable, ask, parsed } from "./outbound";
import { type Env, HttpError, json } from "./util";

/**
 * TheTVDB for people who have no key of their own: the app asks here, and this service signs
 * in with Harbor's project key and caches the answers. Read-only, and only the paths the app uses.
 */
const API = "https://api4.thetvdb.com/v4";
const TTL = 6 * 3600;
/** One call; a request that makes several has REQUEST_MS for them all. */
const CALL_MS = 8_000;
const READ =
  /^(series|episodes|seasons|movies|search|artwork|people|lists|companies|languages|genres)(\/|$)/;

let token: { value: string; until: number } | null = null;

async function call(env: Env, path: string, init: RequestInit, until: number): Promise<Answer> {
  try {
    return await ask(env, `${API}${path}`, init, CALL_MS, until);
  } catch (e) {
    if (e instanceof Unreachable) throw new HttpError(502, "tvdb_unavailable");
    throw e;
  }
}

async function login(env: Env, until: number): Promise<string> {
  if (token && token.until > Date.now()) return token.value;
  const init = {
    method: "POST",
    headers: { "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify({ apikey: env.TVDB_KEY }),
  };
  const r = await call(env, "/login", init, until);
  if (!r.ok) throw new HttpError(502, "tvdb_unavailable");
  const value = parsed<{ data?: { token?: string } }>(r)?.data?.token;
  if (!value) throw new HttpError(502, "tvdb_unavailable");
  // TheTVDB tokens last a month; this one is replaced well before that.
  token = { value, until: Date.now() + 7 * 24 * 3600 * 1000 };
  return value;
}

async function get(
  env: Env,
  path: string,
  until: number,
): Promise<{ status: number; body: unknown }> {
  for (let attempt = 0; attempt < 2; attempt += 1) {
    const headers = {
      Authorization: `Bearer ${await login(env, until)}`,
      Accept: "application/json",
    };
    const r = await call(env, path, { headers }, until);
    if (r.status === 401 && attempt === 0) {
      token = null;
      continue;
    }
    const body = parsed<unknown>(r);
    // A broken answer is not kept for hours as an empty one.
    if (r.ok && r.status !== 204 && body === null) break;
    return { status: r.status, body };
  }
  throw new HttpError(502, "tvdb_unavailable");
}

/** Like `get`, for the answers built here: null when TheTVDB has nothing (404), and any other error throws. */
export async function read<T>(env: Env, path: string, until: number): Promise<T | null> {
  const { status, body } = await get(env, path, until);
  if (status === 404) return null;
  if (status !== 200) throw new HttpError(502, "tvdb_unavailable");
  return body as T;
}

/** An answer to give; one that is `partial` is not kept, so the rest is asked for again. */
type Made = { status?: number; body: unknown; partial?: boolean };

async function cached(request: Request, make: (until: number) => Promise<Made>): Promise<Response> {
  const key = new Request(new URL(request.url).toString(), { method: "GET" });
  const hit = await caches.default.match(key);
  if (hit) return hit;
  const { status, body, partial } = await make(Date.now() + REQUEST_MS);
  const response = json(body, status);
  if (!response.ok || partial) return response;
  response.headers.set("Cache-Control", `public, max-age=${TTL}`);
  await caches.default.put(key, response.clone());
  return response;
}

/** `/api/tvdb/v4/<path>`: the same read answers TheTVDB gives. */
export async function passthrough(request: Request, env: Env, rest: string): Promise<Response> {
  if (!READ.test(rest)) throw new HttpError(404, "not_found");
  const url = new URL(request.url);
  return cached(request, (until) => get(env, `/${rest}${url.search}`, until));
}

async function seriesOf(env: Env, url: URL, until: number): Promise<number | null> {
  const series = Number(url.searchParams.get("series"));
  if (Number.isInteger(series) && series > 0) return series;
  const imdb = url.searchParams.get("imdb") ?? "";
  if (!/^tt\d{5,10}$/.test(imdb)) return null;
  const found = await read<{
    data?: Array<{ series?: { id?: number }; episode?: { seriesId?: number } }>;
  }>(env, `/search/remoteid/${imdb}`, until);
  const hit = found?.data?.[0];
  return hit?.series?.id ?? hit?.episode?.seriesId ?? null;
}

const SEASON_TYPES = new Set(["default", "official", "dvd", "absolute", "alternate", "regional"]);

type Page = { data?: { episodes?: Episode[] }; links?: { next?: number | null } };
type Episode = {
  seasonNumber?: number;
  number?: number;
  absoluteNumber?: number;
  image?: string | null;
};

/** `/api/tvdb/images`: episode pictures keyed `s1e2` and `abs12`, as the app reads them. */
export async function images(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  const type = SEASON_TYPES.has(url.searchParams.get("type") ?? "")
    ? url.searchParams.get("type")!
    : "default";
  return cached(request, async (until) => {
    const id = await seriesOf(env, url, until);
    if (!id) return { body: { images: {} } };
    const map: Record<string, string> = {};
    let partial = false;
    for (let page = 0; page < 6; page += 1) {
      let data: Page | null;
      try {
        data = await read<Page>(env, `/series/${id}/episodes/${type}?page=${page}`, until);
      } catch (e) {
        // The pictures so far are worth having; with none, the app is told to ask again.
        if (Object.keys(map).length === 0) throw e;
        partial = true;
        break;
      }
      for (const e of data?.data?.episodes ?? []) {
        if (!e.image || e.seasonNumber == null || e.number == null) continue;
        map[`s${e.seasonNumber}e${e.number}`] = e.image;
        if (e.seasonNumber !== 0 && e.absoluteNumber && e.absoluteNumber > 0)
          map[`abs${e.absoluteNumber}`] = e.image;
      }
      if (data?.links?.next == null) break;
    }
    return { body: { images: map }, partial };
  });
}

type Art = { image?: string; type?: number; score?: number };

/** `/api/tvdb/artwork`: backgrounds, clear logos and posters for a series. */
export async function artwork(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  return cached(request, async (until) => {
    const id = await seriesOf(env, url, until);
    const empty = { backgrounds: [], clearLogos: [], posters: [] };
    if (!id) return { body: empty };
    const path = `/series/${id}/artworks`;
    const body = await read<{ data?: { artworks?: Art[] } }>(env, path, until);
    const list = (body?.data?.artworks ?? []).filter((a) => a.image);
    const pick = (type: number) =>
      list
        .filter((a) => a.type === type)
        .sort((a, b) => (b.score ?? 0) - (a.score ?? 0))
        .slice(0, 20)
        .map((a) => a.image as string);
    return { body: { backgrounds: pick(3), clearLogos: pick(23), posters: pick(2) } };
  });
}
