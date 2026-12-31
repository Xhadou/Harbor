/**
 * What the service says to everybody alike, kept near whoever asks. Only the addresses in ROUTES go
 * on, and nothing of a request goes with them but the path, the listed parameters and the sender's
 * address, so an answer that is kept can't be about a person. Accounts, sync, friends and the
 * sign-in of a TV stay at the service's own address.
 */
interface Env {
  SERVICE: { fetch(request: Request): Promise<Response> };
}
type Context = { request: Request; env: Env; waitUntil(work: Promise<unknown>): void };

/** For so long after its time an answer is still given at once, and a new one fetched behind it. */
const LATE_S = 3 * 24 * 3600;
/** Less for TheTVDB, which corrects episodes soon after they air. */
const TVDB_LATE_S = 6 * 3600;
/** How long an app may keep one that is late. */
const SOON_S = 60;
const MADE = "x-made";
const KEEP = "x-keep";

type Route = {
  path: RegExp;
  late: number;
  /** The parameters that may go on, and what each may say. Null: any are left behind. */
  query: Record<string, RegExp> | null;
};

const v4 = (rest: string, query: Record<string, RegExp> = {}): Route => ({
  path: new RegExp(`^/api/tvdb/v4/${rest}$`),
  late: TVDB_LATE_S,
  query,
});
const SHOW = { series: /^\d{1,9}$/, imdb: /^tt\d{5,10}$/ };

/** Everything that goes on. Free-text searches at TheTVDB are not on it: they are what was typed. */
const ROUTES: Route[] = [
  { path: /^\/titles\//, late: LATE_S, query: null },
  { path: /^\/rank\/[a-z0-9-]{1,40}\.json$/, late: LATE_S, query: {} },
  { path: /^\/api\/imdb\/(title|episodes|parental)\/tt\d{1,10}$/, late: LATE_S, query: {} },
  {
    path: /^\/api\/tvdb\/images$/,
    late: TVDB_LATE_S,
    query: { ...SHOW, type: /^(default|official|dvd|absolute|alternate|regional)$/ },
  },
  { path: /^\/api\/tvdb\/artwork$/, late: TVDB_LATE_S, query: SHOW },
  v4("search/remoteid/[A-Za-z0-9_]{1,20}"),
  v4("series/\\d{1,9}/extended", {
    meta: /^translations$/,
    short: /^(true|false)$/,
    overviewLang: /^[A-Za-z-]{2,8}$/,
  }),
  v4("(movies|seasons|lists)/\\d{1,9}/extended"),
  v4("series/\\d{1,9}/episodes/[a-z]{2,20}(/[a-z]{2,3})?", {
    page: /^\d{1,2}$/,
    season: /^\d{1,4}$/,
  }),
  v4("seasons/\\d{1,9}/translations/[a-z]{2,3}"),
];

/** The query that goes on, in one order; null when it holds anything that isn't listed. */
function queryOf(route: Route, asked: URLSearchParams): string | null {
  if (!route.query) return "";
  const own = new URLSearchParams();
  for (const [name, value] of asked) {
    const may = Object.hasOwn(route.query, name) ? route.query[name] : undefined;
    if (!may?.test(value) || own.has(name)) return null;
    own.set(name, value);
  }
  own.sort();
  const text = own.toString();
  return text && `?${text}`;
}

export async function onRequest({ request, env, waitUntil }: Context): Promise<Response> {
  if (request.method !== "GET") return plain("Only GET", 405);
  const { origin, pathname, searchParams } = new URL(request.url);
  const route = ROUTES.find((r) => r.path.test(pathname));
  const query = route ? queryOf(route, searchParams) : null;
  // Not in JSON, so an app asks the service itself.
  if (!route || query === null) return plain("Not passed on", 404);
  const key = new Request(origin + pathname + query);
  const cache = (caches as unknown as { default: Cache }).default;

  const fetched = async (): Promise<Response> => {
    const headers = new Headers();
    // The service counts requests per home.
    const from = request.headers.get("CF-Connecting-IP");
    if (from) headers.set("CF-Connecting-IP", from);
    // A picture's answer is where it is: following it would fetch the picture.
    return env.SERVICE.fetch(new Request(key, { headers, redirect: "manual" }));
  };
  const keep = async (answer: Response): Promise<void> => {
    const seconds = secondsOf(answer);
    if (!seconds) return;
    const own = new Response(answer.body, answer);
    own.headers.set(MADE, String(Date.now()));
    own.headers.set(KEEP, String(seconds));
    own.headers.set("Cache-Control", `public, max-age=${seconds + route.late}`);
    await cache.put(key, own);
  };

  const hit = await cache.match(key).catch(() => undefined);
  if (hit) {
    const left =
      Number(hit.headers.get(KEEP)) - (Date.now() - Number(hit.headers.get(MADE))) / 1000;
    if (left <= 0)
      waitUntil(
        fetched()
          .then(keep)
          .catch(() => {}),
      );
    return out(hit, `public, max-age=${left > 0 ? Math.ceil(left) : SOON_S}`);
  }
  try {
    const answer = await fetched();
    if (secondsOf(answer)) waitUntil(keep(answer.clone()).catch(() => {}));
    return out(answer);
  } catch {
    // Not in JSON, which is how an app tells this from the service's own word and asks it directly.
    return plain("The service can't be reached", 503);
  }
}

/** How long the service lets everybody keep it; 0 for errors and for what is nobody else's. */
function secondsOf(answer: Response): number {
  if (answer.status !== 200 && answer.status !== 302) return 0;
  const said = answer.headers.get("Cache-Control") ?? "";
  if (!said.includes("public")) return 0;
  return Number(/max-age=(\d+)/.exec(said)?.[1] ?? 0);
}

function out(answer: Response, rule?: string): Response {
  const own = new Response(answer.body, answer);
  if (rule) own.headers.set("Cache-Control", rule);
  own.headers.delete(MADE);
  own.headers.delete(KEEP);
  return own;
}

const plain = (words: string, status: number): Response =>
  new Response(words, { status, headers: { "Cache-Control": "no-store" } });
