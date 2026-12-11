import { type Env, json } from "./util";

/**
 * IMDb's published ratings (their dataset files, turned into static files by
 * scripts/build-imdb.mjs). Titles are spread over fixed-size files so one request reads one
 * small file, kept in memory for the next ones.
 */
const RATING_SHARDS = 4096;
const EPISODE_SHARDS = 2048;
const KEEP = 24;

const loaded = new Map<string, Promise<Record<string, unknown> | null>>();

function shard(env: Env, url: URL, file: string): Promise<Record<string, unknown> | null> {
  let hit = loaded.get(file);
  if (!hit) {
    hit = env.ASSETS.fetch(new Request(new URL(`/${file}`, url)))
      .then((r) => (r.ok ? (r.json() as Promise<Record<string, unknown>>) : null))
      .catch(() => null);
    loaded.set(file, hit);
    if (loaded.size > KEEP) loaded.delete(loaded.keys().next().value as string);
  }
  return hit;
}

const day = { "Cache-Control": "public, max-age=86400" };

export async function imdb(request: Request, env: Env, path: string): Promise<Response> {
  const url = new URL(request.url);
  const [, , , kind, tt = ""] = path.split("/");
  const id = /^tt(\d{1,10})$/.exec(tt)?.[1];
  if (!id) return json({ error: "validation" }, 400);
  const n = Number(id);
  if (kind === "title") {
    const rating = (await shard(env, url, `r/${n % RATING_SHARDS}.json`))?.[n];
    return json({ rating: typeof rating === "number" ? rating : null }, 200, day);
  }
  if (kind === "episodes") {
    const ratings = (await shard(env, url, `e/${n % EPISODE_SHARDS}.json`))?.[n];
    return json({ ratings: ratings ?? {} }, 200, day);
  }
  // IMDb publishes no parents' guide data, so the app uses its other source for it.
  if (kind === "parental") return json({ categories: [] }, 200, day);
  return json({ error: "not_found" }, 404);
}
