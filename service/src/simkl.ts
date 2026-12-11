import { type Env, json } from "./util";

/**
 * Simkl's community score for the cards, asked of Simkl once per title and kept. Simkl blocks an
 * app that sends it too many id lookups a day, and that app is the one people sign in with to
 * track what they watch, so lookups are capped well under its limit; a title not looked up yet
 * simply shows no score until a later day.
 */
const API = "https://api.simkl.com";
const DAILY_LOOKUPS = 400;
const PER_REQUEST = 6;
const MAX_SPECS = 120;
const FRESH_MS = 7 * 24 * 3600 * 1000;
const SPEC = /^(imdb:tt\d{5,10}|(mal|anidb|anilist|kitsu|simkl):\d{1,9})$/;

type Stored = { spec: string; rating: number | null; at: number };

async function takeLookup(env: Env): Promise<boolean> {
  const now = Date.now();
  const day = new Date(now).toISOString().slice(0, 10);
  const end = now + 24 * 3600 * 1000;
  const key = `simkl:${day}`;
  await env.DB.prepare(
    `INSERT INTO attempts (key, n, until) VALUES (?, 1, ?)
     ON CONFLICT(key) DO UPDATE SET n = n + 1`,
  )
    .bind(key, end)
    .run();
  const row = await env.DB.prepare("SELECT n FROM attempts WHERE key = ?").bind(key).first<{ n: number }>();
  return (row?.n ?? 0) <= DAILY_LOOKUPS;
}

function query(env: Env, extra: Record<string, string>): string {
  return new URLSearchParams({
    client_id: env.SIMKL_CLIENT_ID,
    "app-name": "harbor",
    "app-version": "1",
    ...extra,
  }).toString();
}

async function lookup(env: Env, spec: string): Promise<number | null> {
  const [kind, id] = spec.split(":");
  const to: Record<string, string> = { [kind]: id };
  const found = await fetch(`${API}/redirect?${query(env, { to: "simkl", ...to })}`, {
    redirect: "manual",
    headers: { "User-Agent": "harbor/1 (+https://github.com/Xhadou/Harbor)" },
  });
  const where = found.headers.get("Location") ?? "";
  const match = /\/(movies|tv|anime)\/(\d+)\//.exec(where);
  if (!match) return null;
  const detail = await fetch(`${API}/${match[1]}/${match[2]}?${query(env, {})}`, {
    headers: { "User-Agent": "harbor/1 (+https://github.com/Xhadou/Harbor)" },
  });
  if (!detail.ok) return null;
  const body = (await detail.json().catch(() => null)) as { ratings?: { simkl?: { rating?: unknown } } } | null;
  const rating = body?.ratings?.simkl?.rating;
  return typeof rating === "number" && rating > 0 ? rating : null;
}

export async function ratings(request: Request, env: Env): Promise<Response> {
  const raw = new URL(request.url).searchParams.get("ids") ?? "";
  const specs = [...new Set(raw.toLowerCase().split(",").filter((s) => SPEC.test(s)))].slice(0, MAX_SPECS);
  const out: Record<string, { rating: number } | null> = {};
  if (specs.length === 0) return json({ ratings: out });
  const marks = specs.map(() => "?").join(",");
  const { results } = await env.DB.prepare(`SELECT spec, rating, at FROM simkl_ratings WHERE spec IN (${marks})`)
    .bind(...specs)
    .all<Stored>();
  const known = new Map(results.map((r) => [r.spec, r]));
  let asked = 0;
  for (const spec of specs) {
    const hit = known.get(spec);
    if (hit && Date.now() - hit.at < FRESH_MS) {
      out[spec] = hit.rating == null ? null : { rating: hit.rating };
      continue;
    }
    if (asked >= PER_REQUEST || !(await takeLookup(env))) {
      out[spec] = hit?.rating == null ? null : { rating: hit.rating };
      continue;
    }
    asked += 1;
    let rating: number | null = null;
    try {
      rating = await lookup(env, spec);
    } catch {
      out[spec] = null;
      continue;
    }
    await env.DB.prepare("INSERT OR REPLACE INTO simkl_ratings (spec, rating, at) VALUES (?, ?, ?)").bind(spec, rating, Date.now()).run();
    out[spec] = rating == null ? null : { rating };
  }
  return json({ ratings: out });
}
