export interface Env {
  DB: D1Database;
  /** Secret that signs access tokens (`wrangler secret put TOKEN_KEY`). */
  TOKEN_KEY: string;
  /** Harbor's TheTVDB project key (`wrangler secret put TVDB_KEY`). */
  TVDB_KEY: string;
  /** Harbor's TMDB key (`wrangler secret put TMDB_KEY`); without it search and details answer 503. */
  TMDB_KEY?: string;
  /** Harbor's Simkl app id; public, and the same one the apps sign in with. */
  SIMKL_CLIENT_ID: string;
  /** Lets the weekly refresh upload IMDb ratings; only the scheduled job knows it. */
  ADMIN_KEY: string;
  /** This fork's MyAnimeList app, for a TV signing in through a phone (`wrangler secret put MAL_CLIENT_ID`). */
  MAL_CLIENT_ID?: string;
  /** The AniList app a phone signs a TV in with, when not the Mac's (src/lib/anilist/config.ts). */
  ANILIST_CLIENT_ID?: string;
  /** Local tests only (`--var COUNT_QUERIES:1`): answers carry how many D1 queries they cost. */
  COUNT_QUERIES?: string;
  /** Local tests only (`--var TEST_UPSTREAM:http://127.0.0.1:<port>`): stands in for every other server. */
  TEST_UPSTREAM?: string;
  /** Looks titles up beside TMDB (src/near.ts); without it this Worker does so itself. */
  NEAR?: Fetcher;
  /** Requests a minute per address for the lookups that need no sign-in (src/limits.ts). */
  TVDB_LIMIT?: RateLimit;
  IMDB_LIMIT?: RateLimit;
  SIMKL_LIMIT?: RateLimit;
  RANK_LIMIT?: RateLimit;
  TITLE_LIMIT?: RateLimit;
}

export const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "Authorization, Content-Type",
  "Access-Control-Allow-Methods": "GET, POST, PUT, PATCH, DELETE, OPTIONS",
  "Access-Control-Max-Age": "86400",
};

/**
 * The same Env whose database counts the D1 queries it runs, for the tests' query budget. A query
 * is one execution (run, first, all, raw, exec) or one statement of a batch, which is how D1 counts
 * toward the per-request limit; preparing a statement that is never run costs nothing.
 */
export function countQueries(env: Env): { env: Env; count: () => number } {
  let n = 0;
  // batch() needs the real statements back, not the counting wrappers.
  const real = new WeakMap<object, object>();
  const wrap = (statement: D1PreparedStatement): D1PreparedStatement => {
    const counted = new Proxy(statement, {
      get(target, key) {
        const value = Reflect.get(target, key, target);
        if (typeof value !== "function") return value;
        if (key === "bind")
          return (...args: unknown[]) => wrap(value.apply(target, args) as D1PreparedStatement);
        if (key === "run" || key === "first" || key === "all" || key === "raw")
          return (...args: unknown[]) => {
            n += 1;
            return value.apply(target, args);
          };
        return value.bind(target);
      },
    });
    real.set(counted, statement);
    return counted;
  };
  const db = new Proxy(env.DB, {
    get(target, key) {
      const value = Reflect.get(target, key, target);
      if (typeof value !== "function") return value;
      if (key === "prepare")
        return (...args: unknown[]) => wrap(value.apply(target, args) as D1PreparedStatement);
      if (key === "batch")
        return (statements: D1PreparedStatement[]) => {
          n += statements.length;
          return value.call(
            target,
            statements.map((s) => real.get(s) ?? s),
          );
        };
      if (key === "exec")
        return (...args: unknown[]) => {
          n += 1;
          return value.apply(target, args);
        };
      return value.bind(target);
    },
  });
  return { env: { ...env, DB: db }, count: () => n };
}

export function json(body: unknown, status = 200, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "no-store",
      ...CORS,
      ...headers,
    },
  });
}

/** An error the apps understand: `error` is the code their messages are keyed by. */
export class HttpError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    readonly detail?: string,
    /** Seconds until a limited request may be tried again; sent as `Retry-After` on a 429. */
    readonly retryAfter?: number,
  ) {
    super(code);
  }
  toResponse(): Response {
    const headers: Record<string, string> = {};
    if (this.status === 429)
      headers["Retry-After"] = String(Math.max(1, Math.ceil(this.retryAfter ?? 60)));
    return json(
      this.detail ? { error: this.code, message: this.detail } : { error: this.code },
      this.status,
      headers,
    );
  }
}

/** A 429 that says how long until `until` (ms since the epoch). */
export function rateLimited(until: number): HttpError {
  return new HttpError(429, "rate_limited", undefined, (until - Date.now()) / 1000);
}

const enc = new TextEncoder();

export function b64url(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}

export function fromB64url(text: string): Uint8Array {
  const pad = "=".repeat((4 - (text.length % 4)) % 4);
  const bin = atob(text.replace(/-/g, "+").replace(/_/g, "/") + pad);
  return Uint8Array.from(bin, (c) => c.charCodeAt(0));
}

export function randomToken(bytes = 32): string {
  return b64url(crypto.getRandomValues(new Uint8Array(bytes)));
}

export async function sha256(text: string): Promise<string> {
  const d = await crypto.subtle.digest("SHA-256", enc.encode(text));
  return b64url(new Uint8Array(d));
}

async function hmacKey(secret: string): Promise<CryptoKey> {
  return crypto.subtle.importKey(
    "raw",
    enc.encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign", "verify"],
  );
}

export async function sign(secret: string, text: string): Promise<string> {
  const sig = await crypto.subtle.sign("HMAC", await hmacKey(secret), enc.encode(text));
  return b64url(new Uint8Array(sig));
}

export async function verify(secret: string, text: string, signature: string): Promise<boolean> {
  try {
    return await crypto.subtle.verify(
      "HMAC",
      await hmacKey(secret),
      fromB64url(signature),
      enc.encode(text),
    );
  } catch {
    return false;
  }
}

/** Equal-length comparison that does not stop at the first difference. */
export function sameText(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i += 1) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

export async function readJson(
  request: Request,
  limit = 64 * 1024,
): Promise<Record<string, unknown>> {
  const text = await request.text();
  if (text.length > limit) throw new HttpError(413, "too_large");
  try {
    const body = JSON.parse(text) as unknown;
    if (body && typeof body === "object" && !Array.isArray(body))
      return body as Record<string, unknown>;
  } catch {
    /* falls through */
  }
  throw new HttpError(422, "validation", "invalid");
}

export function str(value: unknown, max: number): string {
  return typeof value === "string" && value.length <= max ? value : "";
}
