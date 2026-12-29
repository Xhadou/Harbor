import type { Env } from "./util";

/**
 * The most a request may spend asking other servers, however many calls it makes. The React app
 * stops waiting for episode pictures after 15 seconds and the native apps after 25, so it is under
 * both: an app hears that a server is down instead of giving up on this one.
 */
export const REQUEST_MS = 12_000;

/** No whole answer in time, or no connection. Callers turn it into the error their app knows. */
export class Unreachable extends Error {}

export type Answer = { status: number; ok: boolean; headers: Headers; text: string };

/**
 * Every call this service makes to another server. It has `ms` for the whole answer, body included,
 * and less when `until` (ms since the epoch, for the request it is part of) comes first.
 */
export async function ask(
  env: Env,
  url: string,
  init: RequestInit,
  ms: number,
  until = Infinity,
): Promise<Answer> {
  const left = Math.min(ms, until - Date.now());
  if (left <= 0) throw new Unreachable();
  try {
    const r = await fetch(address(env, url), { ...init, signal: AbortSignal.timeout(left) });
    return { status: r.status, ok: r.ok, headers: r.headers, text: await r.text() };
  } catch {
    throw new Unreachable();
  }
}

/** The body as JSON; null when it isn't. */
export function parsed<T>(answer: Answer): T | null {
  try {
    return JSON.parse(answer.text) as T;
  } catch {
    return null;
  }
}

/** The real address, or its stand-in on this machine while test/outbound.mjs runs. */
function address(env: Env, url: string): string {
  const stub = env.TEST_UPSTREAM;
  if (!stub || !/^http:\/\/127\.0\.0\.1:\d+$/.test(stub)) return url;
  const to = new URL(url);
  return `${stub}/${to.hostname}${to.pathname}${to.search}`;
}
