/**
 * Harbor's own sync sections that upstream's server will not store: same wire protocol as
 * its /sync/v1/state and /sync/v1/push (src/lib/profile-sync/client.ts), so the apps use
 * one sync engine for both. Identity is the Harbor sign-in, checked against Harbor itself.
 */

interface Env {
  DB: D1Database;
  HARBOR_API: string;
}

/** Sections this Worker keeps. Everything else belongs to Harbor's server. */
const ACCOUNT_SECTIONS = new Set(["vaultkeys", "vaultlink", "devices", "sealed.watchedby"]);
const PROFILE_SECTIONS = new Set([
  "library",
  "vault",
  "sealed.library",
  "sealed.watching",
  "sealed.watched",
]);

// The apps' own limits (src/lib/profile-sync/limits.ts), enforced here as well.
const MAX_WRITES = 16;
const MAX_DOC_BYTES = 96 * 1024;
const MAX_PUSH_BYTES = 192 * 1024;

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "Authorization, Content-Type",
  "Access-Control-Allow-Methods": "GET, POST, OPTIONS",
  "Access-Control-Max-Age": "86400",
};

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json", ...CORS },
  });
}

function validKey(key: unknown): key is string {
  if (typeof key !== "string" || key.length > 120) return false;
  const cut = key.lastIndexOf(":");
  if (cut <= 0) return false;
  const scope = key.slice(0, cut);
  const section = key.slice(cut + 1);
  if (scope === "account") return ACCOUNT_SECTIONS.has(section);
  return PROFILE_SECTIONS.has(section) && /^[A-Za-z0-9_.-]{1,80}$/.test(scope);
}

// ------------------------------------------------------------------ identity

/** Token hash → account id, per isolate. Harbor is asked again after a few minutes. */
const known = new Map<string, { account: string; until: number }>();
const KNOWN_MS = 5 * 60_000;

async function sha256(text: string): Promise<string> {
  const d = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(text));
  return [...new Uint8Array(d)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

class HttpError extends Error {
  constructor(
    readonly status: number,
    message: string,
  ) {
    super(message);
  }
}

async function accountOf(request: Request, env: Env): Promise<string> {
  const auth = request.headers.get("Authorization") ?? "";
  const token = auth.startsWith("Bearer ") ? auth.slice(7).trim() : "";
  if (!token) throw new HttpError(401, "Sign in to Harbor first.");
  const hash = await sha256(token);
  const hit = known.get(hash);
  if (hit && hit.until > Date.now()) return hit.account;
  const r = await fetch(`${env.HARBOR_API}/identity/api/me`, {
    headers: { Authorization: `Bearer ${token}`, Accept: "application/json" },
  });
  // The apps renew a Harbor token on a 401, so pass Harbor's verdict on as it is.
  if (r.status === 401 || r.status === 403) throw new HttpError(401, "Harbor sign-in expired.");
  if (!r.ok) throw new HttpError(502, `Harbor answered ${r.status}.`);
  const body = (await r.json().catch(() => null)) as { user?: { id?: unknown } } | null;
  const account = body?.user?.id;
  if (typeof account !== "string" || !account) throw new HttpError(502, "Harbor sent no account.");
  if (known.size > 5000) known.clear();
  known.set(hash, { account, until: Date.now() + KNOWN_MS });
  return account;
}

// ------------------------------------------------------------------ documents

type Row = { key: string; rev: number; at: string; value: string };

function doc(row: Row) {
  return { key: row.key, rev: row.rev, at: row.at, value: JSON.parse(row.value) as unknown };
}

async function readDoc(env: Env, account: string, key: string): Promise<Row | null> {
  return env.DB.prepare("SELECT key, rev, at, value FROM docs WHERE account = ? AND key = ?")
    .bind(account, key)
    .first<Row>();
}

async function state(env: Env, account: string): Promise<Response> {
  const { results } = await env.DB.prepare("SELECT key, rev, at, value FROM docs WHERE account = ?")
    .bind(account)
    .all<Row>();
  const docs = results.map(doc);
  return json({
    rev: docs.reduce((m, d) => Math.max(m, d.rev), 0),
    serverTime: new Date().toISOString(),
    docs,
  });
}

type Write = { key: string; baseRev: number; value?: unknown; clear?: boolean };

/** A write that lost reports what the server holds; for an absent document that is rev 0. */
async function conflict(env: Env, account: string, key: string) {
  const row = await readDoc(env, account, key);
  return { key, ok: false, current: row ? doc(row) : { key, rev: 0, at: "", value: null } };
}

async function applyWrite(env: Env, account: string, w: Write) {
  const row = await readDoc(env, account, w.key);
  const at = new Date().toISOString();
  if (w.clear) {
    if (!row) return { key: w.key, ok: true, rev: 0 };
    if (row.rev !== w.baseRev) return conflict(env, account, w.key);
    const r = await env.DB.prepare("DELETE FROM docs WHERE account = ? AND key = ? AND rev = ?")
      .bind(account, w.key, w.baseRev)
      .run();
    return r.meta.changes ? { key: w.key, ok: true, rev: 0 } : conflict(env, account, w.key);
  }
  const value = JSON.stringify(w.value);
  if (!row) {
    // Nothing to overwrite: taken whatever revision the device last knew. A document that
    // was cleared starts again from 1, and a device holding an older revision then gets a
    // conflict carrying the new one, which its engine handles like any other.
    const r = await env.DB.prepare(
      "INSERT INTO docs (account, key, rev, at, value) VALUES (?, ?, 1, ?, ?) ON CONFLICT DO NOTHING",
    )
      .bind(account, w.key, at, value)
      .run();
    return r.meta.changes ? { key: w.key, ok: true, rev: 1 } : conflict(env, account, w.key);
  }
  if (row.rev !== w.baseRev) return conflict(env, account, w.key);
  const r = await env.DB.prepare(
    "UPDATE docs SET rev = rev + 1, at = ?, value = ? WHERE account = ? AND key = ? AND rev = ?",
  )
    .bind(at, value, account, w.key, w.baseRev)
    .run();
  return r.meta.changes
    ? { key: w.key, ok: true, rev: w.baseRev + 1 }
    : conflict(env, account, w.key);
}

async function push(request: Request, env: Env, account: string): Promise<Response> {
  const text = await request.text();
  if (text.length > MAX_PUSH_BYTES * 2) return json({ error: "Too large." }, 413);
  let body: { writes?: unknown };
  try {
    body = JSON.parse(text) as { writes?: unknown };
  } catch {
    return json({ error: "Not JSON." }, 422);
  }
  const writes = body.writes;
  if (!Array.isArray(writes) || writes.length === 0) return json({ error: "No writes." }, 422);
  if (writes.length > MAX_WRITES) return json({ error: "Too many writes." }, 413);
  let total = 0;
  for (const w of writes as Write[]) {
    if (!w || !validKey(w.key)) return json({ error: "Unknown section.", key: w?.key }, 422);
    if (typeof w.baseRev !== "number" || !Number.isInteger(w.baseRev) || w.baseRev < 0) {
      return json({ error: "Bad revision.", key: w.key }, 422);
    }
    if (w.clear !== true) {
      if (w.value === undefined || w.value === null) {
        return json({ error: "No value.", key: w.key }, 422);
      }
      const bytes = new TextEncoder().encode(JSON.stringify(w.value)).length;
      if (bytes > MAX_DOC_BYTES) return json({ error: "Document too large.", key: w.key }, 413);
      total += bytes;
    }
  }
  if (total > MAX_PUSH_BYTES) return json({ error: "Too large." }, 413);
  const results = [];
  for (const w of writes as Write[]) results.push(await applyWrite(env, account, w));
  return json({ serverTime: new Date().toISOString(), results });
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
    const path = new URL(request.url).pathname;
    try {
      if (path === "/sync/v1/state" && request.method === "GET") {
        return await state(env, await accountOf(request, env));
      }
      if (path === "/sync/v1/push" && request.method === "POST") {
        return await push(request, env, await accountOf(request, env));
      }
      return json({ error: "Not found." }, 404);
    } catch (e) {
      if (e instanceof HttpError) return json({ error: e.message }, e.status);
      return json({ error: "Server error." }, 500);
    }
  },
} satisfies ExportedHandler<Env>;
