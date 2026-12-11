import { type Env, HttpError, json } from "./util";

/**
 * TheTVDB for people who have no key of their own: the app asks here, and this service signs
 * in with Harbor's project key and caches the answers. Read-only, and only the paths the app uses.
 */
const API = "https://api4.thetvdb.com/v4";
const TTL = 6 * 3600;
const READ = /^(series|episodes|seasons|movies|search|artwork|people|lists|companies|languages|genres)(\/|$)/;

let token: { value: string; until: number } | null = null;

async function login(env: Env): Promise<string> {
  if (token && token.until > Date.now()) return token.value;
  const r = await fetch(`${API}/login`, {
    method: "POST",
    headers: { "Content-Type": "application/json", Accept: "application/json" },
    body: JSON.stringify({ apikey: env.TVDB_KEY }),
  });
  if (!r.ok) throw new HttpError(502, "tvdb_unavailable");
  const body = (await r.json()) as { data?: { token?: string } };
  const value = body.data?.token;
  if (!value) throw new HttpError(502, "tvdb_unavailable");
  // TheTVDB tokens last a month; this one is replaced well before that.
  token = { value, until: Date.now() + 7 * 24 * 3600 * 1000 };
  return value;
}

async function get(env: Env, path: string): Promise<{ status: number; body: unknown }> {
  for (let attempt = 0; attempt < 2; attempt += 1) {
    const r = await fetch(`${API}${path}`, {
      headers: { Authorization: `Bearer ${await login(env)}`, Accept: "application/json" },
    });
    if (r.status === 401 && attempt === 0) {
      token = null;
      continue;
    }
    const body = r.status === 204 ? null : await r.json().catch(() => null);
    return { status: r.status, body };
  }
  throw new HttpError(502, "tvdb_unavailable");
}

async function cached(request: Request, make: () => Promise<Response>): Promise<Response> {
  const key = new Request(new URL(request.url).toString(), { method: "GET" });
  const hit = await caches.default.match(key);
  if (hit) return hit;
  const response = await make();
  if (response.ok) {
    const copy = new Response(response.body, response);
    copy.headers.set("Cache-Control", `public, max-age=${TTL}`);
    await caches.default.put(key, copy.clone());
    return copy;
  }
  return response;
}

/** `/api/tvdb/v4/<path>`: the same read answers TheTVDB gives. */
export async function passthrough(request: Request, env: Env, rest: string): Promise<Response> {
  if (!READ.test(rest)) throw new HttpError(404, "not_found");
  const url = new URL(request.url);
  return cached(request, async () => {
    const { status, body } = await get(env, `/${rest}${url.search}`);
    return json(body, status);
  });
}

async function seriesOf(env: Env, url: URL): Promise<number | null> {
  const series = Number(url.searchParams.get("series"));
  if (Number.isInteger(series) && series > 0) return series;
  const imdb = url.searchParams.get("imdb") ?? "";
  if (!/^tt\d{5,10}$/.test(imdb)) return null;
  const { body } = await get(env, `/search/remoteid/${imdb}`);
  const hit = (body as { data?: Array<{ series?: { id?: number }; episode?: { seriesId?: number } }> } | null)?.data?.[0];
  return hit?.series?.id ?? hit?.episode?.seriesId ?? null;
}

const SEASON_TYPES = new Set(["default", "official", "dvd", "absolute", "alternate", "regional"]);

type Episode = { seasonNumber?: number; number?: number; absoluteNumber?: number; image?: string | null };

/** `/api/tvdb/images`: episode pictures keyed `s1e2` and `abs12`, as the app reads them. */
export async function images(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  const type = SEASON_TYPES.has(url.searchParams.get("type") ?? "") ? url.searchParams.get("type")! : "default";
  return cached(request, async () => {
    const id = await seriesOf(env, url);
    if (!id) return json({ images: {} });
    const map: Record<string, string> = {};
    for (let page = 0; page < 6; page += 1) {
      const { status, body } = await get(env, `/series/${id}/episodes/${type}?page=${page}`);
      if (status !== 200) break;
      const data = body as { data?: { episodes?: Episode[] }; links?: { next?: number | null } };
      for (const e of data.data?.episodes ?? []) {
        if (!e.image || e.seasonNumber == null || e.number == null) continue;
        map[`s${e.seasonNumber}e${e.number}`] = e.image;
        if (e.seasonNumber !== 0 && e.absoluteNumber && e.absoluteNumber > 0) map[`abs${e.absoluteNumber}`] = e.image;
      }
      if (data.links?.next == null) break;
    }
    return json({ images: map });
  });
}

type Art = { image?: string; type?: number; score?: number };

/** `/api/tvdb/artwork`: backgrounds, clear logos and posters for a series. */
export async function artwork(request: Request, env: Env): Promise<Response> {
  const url = new URL(request.url);
  return cached(request, async () => {
    const id = await seriesOf(env, url);
    const empty = { backgrounds: [], clearLogos: [], posters: [] };
    if (!id) return json(empty);
    const { status, body } = await get(env, `/series/${id}/artworks`);
    if (status !== 200) return json(empty);
    const list = ((body as { data?: { artworks?: Art[] } } | null)?.data?.artworks ?? []).filter((a) => a.image);
    const pick = (type: number) =>
      list
        .filter((a) => a.type === type)
        .sort((a, b) => (b.score ?? 0) - (a.score ?? 0))
        .slice(0, 20)
        .map((a) => a.image as string);
    return json({ backgrounds: pick(3), clearLogos: pick(23), posters: pick(2) });
  });
}
