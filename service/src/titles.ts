import { ratingOf } from "./imdb";
import { ask } from "./near";
import { REQUEST_MS } from "./outbound";
import type { Art } from "./title-lookups";
import { type Kind, LISTS, PAGE, type Title, listKey, rated } from "./title-shape";
import { CORS, type Env, HttpError, json } from "./util";

/**
 * Harbor's own answers to what the apps used to ask Cinemeta alone, in Cinemeta's format:
 * lists made once a day (scripts/refresh-titles.mjs), search and details from TMDB, and episodes
 * from TheTVDB (title-lookups.ts). An app that gets anything but a 200 here asks Cinemeta instead,
 * so an answer that isn't whole is an error and never half a title.
 */
const HOUR = 3600;
const DAY = 24 * HOUR;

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
  if (art) return pictureOf(request, env, art[1] as Art, art[2]!);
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

// ------------------------------------------------------------------ search and one title

async function search(request: Request, env: Env, kind: Kind, words: string): Promise<Response> {
  if (!words) return json({ metas: [] });
  if (words.length > 120) throw new HttpError(400, "validation");
  return kept(request, DAY, async (until) =>
    json({ metas: await ask(env, { what: "search", kind, words }, until) }),
  );
}

async function details(env: Env, kind: Kind, tt: string, until: number): Promise<Response> {
  const [meta, rating] = await Promise.all([
    ask(env, { what: "title", kind, tt }, until) as Promise<Title | null>,
    ratingOf(env, tt).catch(() => null),
  ]);
  return json({ meta: meta && rated(meta, rating) });
}

/** Sends the app on to TMDB's picture. */
async function pictureOf(request: Request, env: Env, art: Art, tt: string): Promise<Response> {
  return kept(request, 30 * DAY, async (until) => {
    const to = (await ask(env, { what: "art", art, tt }, until)) as string | null;
    if (!to) return json({ error: "not_found" }, 404);
    return new Response(null, { status: 302, headers: { Location: to, ...CORS } });
  });
}
