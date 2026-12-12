export interface Env {
  DB: D1Database;
  /** Secret that signs access tokens (`wrangler secret put TOKEN_KEY`). */
  TOKEN_KEY: string;
  /** Harbor's TheTVDB project key (`wrangler secret put TVDB_KEY`). */
  TVDB_KEY: string;
  /** Harbor's Simkl app id; public, and the same one the apps sign in with. */
  SIMKL_CLIENT_ID: string;
  /** Lets the weekly refresh upload IMDb ratings; only the scheduled job knows it. */
  ADMIN_KEY: string;
  /** Optional: where bug reports are also posted as GitHub issues is left to the owner. */
}

export const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "Authorization, Content-Type",
  "Access-Control-Allow-Methods": "GET, POST, PUT, PATCH, DELETE, OPTIONS",
  "Access-Control-Max-Age": "86400",
};

export function json(body: unknown, status = 200, headers: Record<string, string> = {}): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", "Cache-Control": "no-store", ...CORS, ...headers },
  });
}

/** An error the apps understand: `error` is the code their messages are keyed by. */
export class HttpError extends Error {
  constructor(
    readonly status: number,
    readonly code: string,
    readonly detail?: string,
  ) {
    super(code);
  }
  toResponse(): Response {
    return json(this.detail ? { error: this.code, message: this.detail } : { error: this.code }, this.status);
  }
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
  return crypto.subtle.importKey("raw", enc.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, [
    "sign",
    "verify",
  ]);
}

export async function sign(secret: string, text: string): Promise<string> {
  const sig = await crypto.subtle.sign("HMAC", await hmacKey(secret), enc.encode(text));
  return b64url(new Uint8Array(sig));
}

export async function verify(secret: string, text: string, signature: string): Promise<boolean> {
  try {
    return await crypto.subtle.verify("HMAC", await hmacKey(secret), fromB64url(signature), enc.encode(text));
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

export async function readJson(request: Request, limit = 64 * 1024): Promise<Record<string, unknown>> {
  const text = await request.text();
  if (text.length > limit) throw new HttpError(413, "too_large");
  try {
    const body = JSON.parse(text) as unknown;
    if (body && typeof body === "object" && !Array.isArray(body)) return body as Record<string, unknown>;
  } catch {
    /* falls through */
  }
  throw new HttpError(422, "validation", "invalid");
}

export function str(value: unknown, max: number): string {
  return typeof value === "string" && value.length <= max ? value : "";
}
