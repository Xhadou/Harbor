/**
 * Films and shows from Harbor's service, kept near whoever asks. Only `/titles/*` comes here, and
 * nothing of a request goes on but its path and its sender's address, so an answer that is kept
 * can't be about a person. Accounts and sync stay at the service's own address.
 */
interface Env {
  SERVICE: { fetch(request: Request): Promise<Response> };
}
type Context = { request: Request; env: Env; waitUntil(work: Promise<unknown>): void };

/** For so long after its time an answer is still given at once, and a new one fetched behind it. */
const LATE_S = 3 * 24 * 3600;
/** How long an app may keep one that is late. */
const SOON_S = 60;
const MADE = "x-made";
const KEEP = "x-keep";

export async function onRequest({ request, env, waitUntil }: Context): Promise<Response> {
  if (request.method !== "GET") return plain("Only GET", 405);
  const { origin, pathname } = new URL(request.url);
  const key = new Request(origin + pathname);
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
    own.headers.set("Cache-Control", `public, max-age=${seconds + LATE_S}`);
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
