import { clientAddress } from "./auth";
import { type Env, rateLimited } from "./util";

/**
 * Limits for the lookups that need no sign-in, counted per address by Cloudflare's rate limiting
 * binding, which costs no database rows. The numbers are in wrangler.toml, with where they come from.
 */
const PERIOD_MS = 60_000;

function limiterOf(env: Env, path: string): RateLimit | undefined {
  if (path.startsWith("/api/tvdb/")) return env.TVDB_LIMIT;
  if (path.startsWith("/api/imdb/")) return env.IMDB_LIMIT;
  if (path === "/api/simkl/ratings") return env.SIMKL_LIMIT;
  if (path.startsWith("/rank/")) return env.RANK_LIMIT;
  if (path.startsWith("/titles/")) return env.TITLE_LIMIT;
  return undefined;
}

/** One home has a whole IPv6 /64, and each device in it changes address, so the /64 is counted. */
function homeOf(address: string): string {
  if (!address.includes(":") || address.includes(".")) return address;
  const [head, tail] = address.toLowerCase().split("::");
  const left = head ? head.split(":") : [];
  const right = tail ? tail.split(":") : [];
  const zeros = tail === undefined ? 0 : Math.max(0, 8 - left.length - right.length);
  return [...left, ...Array<string>(zeros).fill("0"), ...right].slice(0, 4).join(":");
}

/** Answers 429 once an address asks too often. Without the binding (an older setup) nothing is limited. */
export async function limitLookups(request: Request, env: Env, path: string): Promise<void> {
  const limiter = limiterOf(env, path);
  if (!limiter) return;
  const { success } = await limiter.limit({ key: homeOf(clientAddress(request)) });
  // The binding does not say when its window ends; a whole one is always enough.
  if (!success) throw rateLimited(Date.now() + PERIOD_MS);
}
