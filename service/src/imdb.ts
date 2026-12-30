import { type Env, HttpError, json, sameText } from "./util";

/**
 * IMDb's published ratings (their dataset files), split by scripts/refresh-imdb.mjs into fixed-size
 * pieces kept in the database, so one request reads one small row. The pieces are replaced
 * every week by a scheduled job (.github/workflows/imdb-refresh.yml).
 */
const RATING_SHARDS = 4096;
const EPISODE_SHARDS = 2048;
const KEEP = 24;
const FRESH_MS = 30 * 60 * 1000;
const MAX_UPLOAD_SHARDS = 60;

const loaded = new Map<string, { at: number; body: Promise<Record<string, unknown> | null> }>();

function shard(env: Env, key: string): Promise<Record<string, unknown> | null> {
  const hit = loaded.get(key);
  if (hit && Date.now() - hit.at < FRESH_MS) return hit.body;
  const body = env.DB.prepare("SELECT body FROM imdb_shards WHERE key = ?")
    .bind(key)
    .first<{ body: string }>()
    .then((row) => (row ? (JSON.parse(row.body) as Record<string, unknown>) : null));
  loaded.set(key, { at: Date.now(), body });
  body.catch(() => loaded.delete(key));
  if (loaded.size > KEEP) loaded.delete(loaded.keys().next().value as string);
  return body;
}

/** IMDb's score of a title, when it has one. */
export async function ratingOf(env: Env, tt: string): Promise<number | null> {
  const n = Number(tt.slice(2));
  const rating = (await shard(env, `r/${n % RATING_SHARDS}`))?.[n];
  return typeof rating === "number" ? rating : null;
}

const day = { "Cache-Control": "public, max-age=86400" };

export async function imdb(env: Env, path: string): Promise<Response> {
  const [, , , kind, tt = ""] = path.split("/");
  if (kind === "status") {
    const row = await env.DB.prepare("SELECT body FROM imdb_shards WHERE key = 'updated'").first<{
      body: string;
    }>();
    return json({ updated: row?.body ?? null });
  }
  const id = /^tt(\d{1,10})$/.exec(tt)?.[1];
  if (!id) return json({ error: "validation" }, 400);
  const n = Number(id);
  if (kind === "title") return json({ rating: await ratingOf(env, tt) }, 200, day);
  if (kind === "episodes") {
    const ratings = (await shard(env, `e/${n % EPISODE_SHARDS}`))?.[n];
    return json({ ratings: ratings ?? {} }, 200, day);
  }
  // IMDb publishes no parents' guide data, so the app uses its other source for it.
  if (kind === "parental") return json({ categories: [] }, 200, day);
  return json({ error: "not_found" }, 404);
}

/** The weekly job sends the pieces here, a few dozen at a time. */
export async function uploadImdb(request: Request, env: Env): Promise<Response> {
  const given = (request.headers.get("Authorization") ?? "").replace(/^Bearer /, "");
  if (!env.ADMIN_KEY || !(await sameText(given, env.ADMIN_KEY)))
    throw new HttpError(401, "unauthorized");
  const body = (await request.json().catch(() => null)) as {
    shards?: Record<string, string>;
  } | null;
  const entries = Object.entries(body?.shards ?? {});
  if (entries.length === 0 || entries.length > MAX_UPLOAD_SHARDS)
    throw new HttpError(400, "validation");
  for (const [key] of entries)
    if (!/^(r|e)\/\d{1,4}$|^updated$/.test(key)) throw new HttpError(400, "validation");
  await env.DB.batch(
    entries.map(([key, text]) =>
      env.DB.prepare("INSERT OR REPLACE INTO imdb_shards (key, body) VALUES (?, ?)").bind(
        key,
        String(text),
      ),
    ),
  );
  for (const [key] of entries) loaded.delete(key);
  return json({ ok: true, stored: entries.length });
}
