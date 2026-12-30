import { adminOnly } from "./moderation";
import { type Env, HttpError, json, readJson } from "./util";

/**
 * The lists on the People page. A weekly job (.github/workflows/rankings-refresh.yml) builds them
 * from TMDB and sends them here; the apps read them from /rank/<name>.json. Each list is one row.
 */
const MAX_UPLOAD = 40;
const MAX_BODY = 600 * 1024;
const NAME = /^(manifest|[a-z]{3,12}-[a-z]{3,12}-[a-z0-9]{2,8})$/;

export async function rankFile(env: Env, path: string): Promise<Response> {
  const name = /^\/rank\/([a-z0-9-]+)\.json$/.exec(path)?.[1];
  if (!name || !NAME.test(name)) throw new HttpError(404, "not_found");
  const row = await env.DB.prepare("SELECT body FROM rank_lists WHERE key = ?")
    .bind(name)
    .first<{ body: string }>();
  if (!row) throw new HttpError(404, "not_found");
  return new Response(row.body, {
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "public, max-age=3600",
      "Access-Control-Allow-Origin": "*",
    },
  });
}

/** The job sends lists a few at a time; an empty text removes a list. */
export const uploadRankings = (request: Request, env: Env): Promise<Response> =>
  store(request, env, NAME);

/** The daily lists of films and shows (titles.ts), kept in the same table. */
export const uploadTitles = (request: Request, env: Env): Promise<Response> =>
  store(request, env, /^titles\/(movie|series)\/[A-Za-z-]{2,20}\/\d$/);

async function store(request: Request, env: Env, name: RegExp): Promise<Response> {
  await adminOnly(request, env);
  const body = await readJson(request, MAX_BODY * 4);
  const entries = Object.entries((body.lists ?? {}) as Record<string, unknown>);
  if (entries.length === 0 || entries.length > MAX_UPLOAD) throw new HttpError(400, "validation");
  for (const [key, text] of entries) {
    if (!name.test(key) || typeof text !== "string" || text.length > MAX_BODY)
      throw new HttpError(400, "validation");
    if (text) {
      try {
        JSON.parse(text);
      } catch {
        throw new HttpError(400, "validation");
      }
    }
  }
  await env.DB.batch(
    entries.map(([key, text]) =>
      text
        ? env.DB.prepare("INSERT OR REPLACE INTO rank_lists (key, body) VALUES (?, ?)").bind(
            key,
            text,
          )
        : env.DB.prepare("DELETE FROM rank_lists WHERE key = ?").bind(key),
    ),
  );
  return json({ ok: true, stored: entries.length });
}
