import { HARBOR_API_BASE, HARBOR_TITLES_BASE, HARBOR_TVDB_BASE } from "@/lib/config/endpoints";
import { safeFetch } from "@/lib/safe-fetch";

/**
 * What Harbor's service says to everybody alike has two doors: one near whoever asks
 * (service/pages), and the service's own address for when that one is shut. Only questions that
 * say nothing of who asks may go through here: no headers can be given.
 */
const WAIT_MS = 30_000;
const NEAR_WAIT_MS = 3_000;
/** TheTVDB itself can take a while over a long show that nobody asked for lately. */
const NEAR_TVDB_WAIT_MS = 6_000;
const PAUSE_MS = 10 * 60_000;

/** What the near door passes on: ROUTES in service/pages/forward.ts. Never what was typed. */
const NEAR_PATHS = [
  /^\/titles\//,
  /^\/rank\/[a-z0-9-]{1,40}\.json$/,
  /^\/api\/imdb\/(title|episodes|parental)\/tt\d{1,10}$/,
  /^\/api\/tvdb\/images\?(series=\d{1,9}|imdb=tt\d{5,10})&type=(default|official|dvd|absolute|alternate|regional)$/,
  /^\/api\/tvdb\/artwork\?(series=\d{1,9}|imdb=tt\d{5,10})$/,
  /^\/api\/tvdb\/v4\/search\/remoteid\/\w{1,20}$/,
  /^\/api\/tvdb\/v4\/series\/\d{1,9}\/extended(\?meta=translations&short=false|\?short=true(&overviewLang=[A-Za-z-]{2,8})?)?$/,
  /^\/api\/tvdb\/v4\/(movies|seasons|lists)\/\d{1,9}\/extended$/,
  /^\/api\/tvdb\/v4\/series\/\d{1,9}\/episodes\/[a-z]{2,20}(\/[a-z]{2,3})?(\?page=\d{1,2}|\?season=\d{1,4})?$/,
  /^\/api\/tvdb\/v4\/seasons\/\d{1,9}\/translations\/[a-z]{2,3}$/,
];

type Send = (url: string, init: RequestInit) => Promise<Response>;
export type Answer = { ok: boolean; status: number; json(): Promise<unknown> };

let nearPausedUntil = 0;

export function resetNearDoor(): void {
  nearPausedUntil = 0;
}

/** Which door to ask at for what the near one passes on. */
export const publicDoor = (): string =>
  Date.now() < nearPausedUntil ? HARBOR_API_BASE : HARBOR_TITLES_BASE;

function doorFor(path: string, own: string): string {
  // Lookups pointed at another service stay there.
  if (own !== HARBOR_API_BASE || !NEAR_PATHS.some((may) => may.test(path))) return own;
  return publicDoor();
}

/** What a door says, body and all; rejects when it doesn't in time. */
async function say(url: string, wait: number, send: Send): Promise<Answer & { isJson: boolean }> {
  const controller = new AbortController();
  let timer: ReturnType<typeof setTimeout> | undefined;
  const late = new Promise<never>((_, reject) => {
    timer = setTimeout(() => {
      reject(new DOMException("No answer in time", "TimeoutError"));
      controller.abort();
    }, wait);
  });
  const read = async () => {
    const { signal } = controller;
    const res = await send(url, { signal });
    const body = await res.json().then(
      (value: unknown) => ({ value }),
      () => null,
    );
    return {
      ok: res.ok,
      status: res.status,
      isJson: body !== null,
      json: async () => {
        if (!body) throw new SyntaxError("The answer isn't JSON");
        return body.value;
      },
    };
  };
  try {
    return await Promise.race([read(), late]);
  } finally {
    clearTimeout(timer);
  }
}

/**
 * Asks Harbor's service for `path`, at the near door first where that passes it on. Whatever comes
 * from there in JSON, a "not found" too, is the service's own word and isn't asked for twice.
 * `wait` is for each door. Rejects when neither answers.
 */
export async function askHarbor(
  path: string,
  { wait = WAIT_MS, send = safeFetch }: { wait?: number; send?: Send } = {},
): Promise<Answer> {
  const isTvdb = path.startsWith("/api/tvdb/");
  const own = isTvdb ? HARBOR_TVDB_BASE : HARBOR_API_BASE;
  const door = doorFor(path, own);
  if (door === own) return say(`${own}${path}`, wait, send);
  const nearWait = Math.min(wait, isTvdb ? NEAR_TVDB_WAIT_MS : NEAR_WAIT_MS);
  const near = await say(`${door}${path}`, nearWait, send).catch(() => null);
  if (near?.isJson) return near;
  const answer = await say(`${own}${path}`, wait, send);
  if (answer.isJson) nearPausedUntil = Date.now() + PAUSE_MS;
  return answer;
}
