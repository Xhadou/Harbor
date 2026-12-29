import { type Answer, REQUEST_MS, Unreachable, ask, parsed } from "./outbound";
import { type Env, json } from "./util";

/**
 * Simkl's community score for the cards, asked of Simkl once per title and kept. Simkl blocks an
 * app that sends it too many id lookups a day, and that app is the one people sign in with to
 * track what they watch, so lookups are capped well under its limit; a title not looked up yet
 * simply shows no score until a later day.
 */
const API = "https://api.simkl.com";
const DAILY_LOOKUPS = 400;
/** Each costs two queries, so a request needs 13 at most; D1's free plan allows 50. */
const PER_REQUEST = 6;
/** One call; a request that makes several has REQUEST_MS for them all. */
const CALL_MS = 5_000;
const MAX_SPECS = 120;
const FRESH_MS = 7 * 24 * 3600 * 1000;
const SPEC = /^(imdb:tt\d{5,10}|(mal|anidb|anilist|kitsu|simkl):\d{1,9})$/;

type Stored = { spec: string; rating: number | null; at: number };

/**
 * Takes one of the day's lookups; false once they are spent, which writes nothing. It is one
 * statement, so requests at the same time can't take more than there are.
 */
async function takeLookup(env: Env): Promise<boolean> {
  const now = Date.now();
  const day = new Date(now).toISOString().slice(0, 10);
  const taken = await env.DB.prepare(
    `INSERT INTO attempts (key, n, until) VALUES (?, 1, ?)
     ON CONFLICT(key) DO UPDATE SET n = n + 1 WHERE n < ? RETURNING n`,
  )
    .bind(`simkl:${day}`, now + 24 * 3600 * 1000, DAILY_LOOKUPS)
    .first();
  return taken !== null;
}

function query(env: Env, extra: Record<string, string>): string {
  return new URLSearchParams({
    client_id: env.SIMKL_CLIENT_ID,
    "app-name": "harbor",
    "app-version": "1",
    ...extra,
  }).toString();
}

/** Whether this says something about the title, and not that Simkl is down or turned the app away. */
function answers(r: Answer): boolean {
  return r.status <= 400 || r.status === 404;
}

/** The score, or null when Simkl has none for the title. Throws when Simkl didn't say. */
async function lookup(env: Env, spec: string, until: number): Promise<number | null> {
  const [kind, id] = spec.split(":");
  const to: Record<string, string> = { [kind]: id };
  const headers = { "User-Agent": "harbor/1 (+https://github.com/Xhadou/Harbor)" };
  const from = `${API}/redirect?${query(env, { to: "simkl", ...to })}`;
  const found = await ask(env, from, { redirect: "manual", headers }, CALL_MS, until);
  if (!answers(found)) throw new Error(`simkl ${found.status}`);
  const where = found.headers.get("Location") ?? "";
  const match = /\/(movies|tv|anime)\/(\d+)\//.exec(where);
  if (!match) return null;
  const about = `${API}/${match[1]}/${match[2]}?${query(env, {})}`;
  const detail = await ask(env, about, { headers }, CALL_MS, until);
  if (!answers(detail)) throw new Error(`simkl ${detail.status}`);
  if (!detail.ok) return null;
  const body = parsed<{ ratings?: { simkl?: { rating?: unknown } } }>(detail);
  if (!body) throw new Error("simkl sent no JSON");
  const rating = body.ratings?.simkl?.rating;
  return typeof rating === "number" && rating > 0 ? rating : null;
}

export async function ratings(request: Request, env: Env): Promise<Response> {
  const raw = new URL(request.url).searchParams.get("ids") ?? "";
  const specs = [
    ...new Set(
      raw
        .toLowerCase()
        .split(",")
        .filter((s) => SPEC.test(s)),
    ),
  ].slice(0, MAX_SPECS);
  const out: Record<string, { rating: number } | null> = {};
  if (specs.length === 0) return json({ ratings: out });
  // One parameter, however many titles: D1 takes at most 100 in a query.
  const { results } = await env.DB.prepare(
    "SELECT spec, rating, at FROM simkl_ratings WHERE spec IN (SELECT value FROM json_each(?))",
  )
    .bind(JSON.stringify(specs))
    .all<Stored>();
  const known = new Map(results.map((r) => [r.spec, r]));
  const until = Date.now() + REQUEST_MS;
  let left = PER_REQUEST;
  for (const spec of specs) {
    const hit = known.get(spec);
    if (hit && Date.now() - hit.at < FRESH_MS) {
      out[spec] = hit.rating == null ? null : { rating: hit.rating };
      continue;
    }
    if (left > 0 && (Date.now() >= until || !(await takeLookup(env)))) left = 0;
    if (left === 0) {
      out[spec] = hit?.rating == null ? null : { rating: hit.rating };
      continue;
    }
    left -= 1;
    let rating: number | null = null;
    try {
      rating = await lookup(env, spec, until);
    } catch (e) {
      // Not kept, so it is asked again; until then an older score stands. The rest would hang too.
      if (e instanceof Unreachable) left = 0;
      out[spec] = hit?.rating == null ? null : { rating: hit.rating };
      continue;
    }
    await env.DB.prepare("INSERT OR REPLACE INTO simkl_ratings (spec, rating, at) VALUES (?, ?, ?)")
      .bind(spec, rating, Date.now())
      .run();
    out[spec] = rating == null ? null : { rating };
  }
  return json({ ratings: out });
}
