import { checkRate, clientAddress, noteFailure } from "./auth";
import { page } from "./handover-page";
import { ask, parsed } from "./outbound";
import { type Env, HttpError, json, randomToken, readJson, sha256, str } from "./util";

/**
 * A TV asks a phone for what a remote can't type well (a key, an addon's address) or can't do at
 * all (a MyAnimeList or AniList sign-in), or to be signed in to Harbor ("setup"). The TV opens a session here with its public key and a
 * description signed with a short code it shows; the phone opens `/tv#<id>.<code>`, seals the
 * answer to the key and the code (handover-page.ts), and the TV polls for it. The code is only
 * ever in the fragment, so what is kept here can't be opened here. Sessions last ten minutes.
 */
export const HANDOVER_MS = 10 * 60 * 1000;
const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const ID = /^[A-HJ-NP-Z2-9]{10}$/;
const SERVICES = new Set(["mal", "anilist"]);

const MAL_AUTHORIZE_URL = "https://myanimelist.net/v1/oauth2/authorize";
const MAL_TOKEN_URL = "https://myanimelist.net/v1/oauth2/token";
const MAL_ME_URL = "https://api.myanimelist.net/v2/users/@me";
/**
 * The code works once, so giving up early throws away a sign-in that was about to succeed. A phone
 * waits on this page for a minute or so; both together stay well under that.
 */
const MAL_TOKEN_MS = 20_000;
const MAL_ME_MS = 8_000;
const ANILIST_AUTHORIZE_URL = "https://anilist.co/api/v2/oauth/authorize";
/** This fork's AniList app (src/lib/anilist/config.ts); `ANILIST_CLIENT_ID` can name another. */
const ANILIST_CLIENT_ID = "59748";

type Row = { pub: string; ask: string; mac: string; answer: string | null; expires: number };

export async function handover(request: Request, env: Env, path: string): Promise<Response | null> {
  if (path !== "/tv" && !path.startsWith("/tv/")) return null;
  const method = request.method;
  if (method === "GET" && (path === "/tv" || path === "/tv/oauth/anilist/callback")) return html();
  if (method === "POST" && path === "/tv/handover") return create(request, env);
  const m = /^\/tv\/handover\/([^/]+)(\/answer)?$/.exec(path);
  if (m) {
    const id = m[1];
    if (!ID.test(id)) throw new HttpError(404, "not_found");
    if (m[2] && method === "POST") return answer(request, env, id);
    if (!m[2] && method === "GET") return read(env, id);
    if (!m[2] && method === "DELETE") return end(request, env, id);
    return null;
  }
  if (method === "GET" && path === "/tv/oauth/mal/start") return malStart(request, env);
  if (method === "GET" && path === "/tv/oauth/mal/callback") return malBack(request, env);
  if (method === "GET" && path === "/tv/oauth/anilist/start") return anilistStart(request, env);
  return null;
}

function newId(): string {
  let out = "";
  for (const b of crypto.getRandomValues(new Uint8Array(10))) out += ALPHABET[b & 31];
  return out;
}

/** Only the shapes the TV sends (PhoneHandover.kt `askJson`), so the page never shows anything else. */
function validAsk(text: string): boolean {
  try {
    const ask = JSON.parse(text) as Record<string, unknown>;
    if (typeof ask.title !== "string" || typeof ask.hint !== "string") return false;
    if (ask.kind === "signin") return typeof ask.service === "string" && SERVICES.has(ask.service);
    if (ask.kind === "setup") return typeof ask.device === "string" && ask.device !== "";
    if (ask.kind !== "text" || !Array.isArray(ask.fields)) return false;
    return (
      ask.fields.length > 0 &&
      ask.fields.length <= 8 &&
      ask.fields.every(
        (f: Record<string, unknown>) =>
          f && typeof f.key === "string" && f.key && typeof f.label === "string",
      )
    );
  } catch {
    return false;
  }
}

async function create(request: Request, env: Env): Promise<Response> {
  const body = await readJson(request, 8 * 1024);
  const pub = str(body.pub, 120);
  const ask = str(body.ask, 4096);
  const mac = str(body.mac, 64);
  if (!pub || !mac || !validAsk(ask)) throw new HttpError(422, "validation", "invalid");
  // Counted like sign-ups: a TV left on an asking page opens six an hour, and every asking page
  // opens one whether the phone is used or not.
  const ip = `handover:${clientAddress(request)}`;
  await checkRate(env, ip, 60);
  const key = randomToken();
  const expires = Date.now() + HANDOVER_MS;
  let id = "";
  for (let tries = 0; tries < 3 && !id; tries += 1) {
    const candidate = newId();
    const made = await env.DB.prepare(
      "INSERT INTO handovers (id, owner, pub, ask, mac, expires) VALUES (?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
    )
      .bind(candidate, await sha256(key), pub, ask, mac, expires)
      .run();
    if (made.meta.changes) id = candidate;
  }
  if (!id) throw new HttpError(500, "server_error");
  await noteFailure(env, ip, 60 * 60 * 1000);
  return json({ id, key, ttl: HANDOVER_MS, expires }, 201);
}

async function row(env: Env, id: string): Promise<Row | null> {
  return env.DB.prepare(
    "SELECT pub, ask, mac, answer, expires FROM handovers WHERE id = ? AND expires > ?",
  )
    .bind(id, Date.now())
    .first<Row>();
}

/** The TV polls this; the phone reads the ask from it. The answer is sealed, so either may see it. */
async function read(env: Env, id: string): Promise<Response> {
  const r = await row(env, id);
  if (!r) throw new HttpError(404, "not_found");
  return json({
    pub: r.pub,
    ask: r.ask,
    mac: r.mac,
    expires: r.expires,
    answer: r.answer ? JSON.parse(r.answer) : null,
  });
}

/** A later answer replaces an earlier one: the TV passes over one it can't open (a mistyped code). */
async function answer(request: Request, env: Env, id: string): Promise<Response> {
  const body = await readJson(request, 24 * 1024);
  const sealed = { pub: str(body.pub, 120), iv: str(body.iv, 32), ct: str(body.ct, 20 * 1024) };
  if (!sealed.pub || !sealed.iv || !sealed.ct) throw new HttpError(422, "validation", "invalid");
  const done = await env.DB.prepare("UPDATE handovers SET answer = ? WHERE id = ? AND expires > ?")
    .bind(JSON.stringify(sealed), id, Date.now())
    .run();
  if (!done.meta.changes) throw new HttpError(404, "not_found");
  return json({ ok: true });
}

/** The TV is done with it, answered or not. Only the TV that opened it holds the key. */
async function end(request: Request, env: Env, id: string): Promise<Response> {
  const key = (request.headers.get("Authorization") ?? "").replace(/^Bearer\s+/i, "");
  if (!key) throw new HttpError(401, "unauthorized");
  const gone = await env.DB.prepare("DELETE FROM handovers WHERE id = ? AND owner = ?")
    .bind(id, await sha256(key))
    .run();
  if (!gone.meta.changes) throw new HttpError(404, "not_found");
  return json({ ok: true });
}

// ------------------------------------------------------------------ the page and sign-ins

function html(result?: Record<string, string>): Response {
  const nonce = randomToken(16);
  return new Response(page(nonce, result), {
    headers: {
      "Content-Type": "text/html; charset=utf-8",
      "Cache-Control": "no-store",
      "Referrer-Policy": "no-referrer",
      "X-Content-Type-Options": "nosniff",
      "Content-Security-Policy": `default-src 'none'; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'; connect-src 'self' https://graphql.anilist.co; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`,
    },
  });
}

/** A sign-in session that is still open, for the service it asked for; null otherwise. */
async function signInFor(env: Env, id: string, service: string): Promise<Row | null> {
  if (!ID.test(id)) return null;
  const r = await row(env, id);
  if (!r) return null;
  const ask = JSON.parse(r.ask) as { kind?: string; service?: string };
  return ask.kind === "signin" && ask.service === service ? r : null;
}

function redirect(to: string): Response {
  return new Response(null, {
    status: 302,
    headers: { Location: to, "Cache-Control": "no-store", "Referrer-Policy": "no-referrer" },
  });
}

function callbackUrl(request: Request, service: string): string {
  return `${new URL(request.url).origin}/tv/oauth/${service}/callback`;
}

/**
 * MyAnimeList with PKCE, as the Mac signs in (src/lib/mal/auth.ts), but finished here: its token
 * endpoint only answers a server. The verifier stays here and is used once.
 */
async function malStart(request: Request, env: Env): Promise<Response> {
  const id = new URL(request.url).searchParams.get("h") ?? "";
  if (!(await signInFor(env, id, "mal"))) return html({ id, error: "ended" });
  const clientId = env.MAL_CLIENT_ID?.trim();
  if (!clientId) return html({ id, error: "unavailable" });
  const verifier = randomToken(48);
  const state = randomToken(24);
  await env.DB.prepare(
    "UPDATE handovers SET oauth_state = ?, oauth_verifier = ? WHERE id = ? AND expires > ?",
  )
    .bind(state, verifier, id, Date.now())
    .run();
  const params = new URLSearchParams({
    response_type: "code",
    client_id: clientId,
    redirect_uri: callbackUrl(request, "mal"),
    code_challenge: verifier,
    code_challenge_method: "plain",
    state,
  });
  return redirect(`${MAL_AUTHORIZE_URL}?${params}`);
}

async function malBack(request: Request, env: Env): Promise<Response> {
  const params = new URL(request.url).searchParams;
  const state = str(params.get("state"), 64);
  if (!state) return html({ id: "", error: "ended" });
  const found = await env.DB.prepare(
    "SELECT id, oauth_verifier AS verifier FROM handovers WHERE oauth_state = ? AND expires > ?",
  )
    .bind(state, Date.now())
    .first<{ id: string; verifier: string }>();
  if (!found) return html({ id: "", error: "ended" });
  await env.DB.prepare(
    "UPDATE handovers SET oauth_state = NULL, oauth_verifier = NULL WHERE id = ?",
  )
    .bind(found.id)
    .run();
  const code = params.get("code");
  if (!code) return html({ id: found.id, error: "denied" });
  const clientId = env.MAL_CLIENT_ID?.trim() ?? "";
  try {
    const res = await ask(
      env,
      MAL_TOKEN_URL,
      {
        method: "POST",
        headers: { "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({
          client_id: clientId,
          grant_type: "authorization_code",
          code,
          code_verifier: found.verifier,
          redirect_uri: callbackUrl(request, "mal"),
        }),
      },
      MAL_TOKEN_MS,
    );
    const t = res.ok
      ? parsed<{ access_token?: string; refresh_token?: string; expires_in?: number }>(res)
      : null;
    if (!t?.access_token) return html({ id: found.id, error: "refused" });
    // Not kept: the tokens go to the phone, which seals them for the TV.
    return html({
      id: found.id,
      access_token: t.access_token,
      refresh_token: t.refresh_token ?? "",
      expires_at: String(Date.now() + (t.expires_in ?? 0) * 1000),
      username: (await malName(env, t.access_token)) ?? "unknown",
    });
  } catch {
    return html({ id: found.id, error: "refused" });
  }
}

/** The name is only shown: the sign-in is good without it, and its code can't be used again. */
async function malName(env: Env, token: string): Promise<string | undefined> {
  try {
    const headers = { Authorization: `Bearer ${token}` };
    const me = await ask(env, MAL_ME_URL, { headers }, MAL_ME_MS);
    return me.ok ? parsed<{ name?: string }>(me)?.name : undefined;
  } catch {
    return undefined;
  }
}

/**
 * AniList's implicit grant, as the Mac signs in: the token comes back in the fragment of the
 * callback page, so it goes from AniList to the phone without passing through here.
 */
async function anilistStart(request: Request, env: Env): Promise<Response> {
  const id = new URL(request.url).searchParams.get("h") ?? "";
  if (!(await signInFor(env, id, "anilist"))) return html({ id, error: "ended" });
  const params = new URLSearchParams({
    client_id: env.ANILIST_CLIENT_ID?.trim() || ANILIST_CLIENT_ID,
    response_type: "token",
  });
  return redirect(`${ANILIST_AUTHORIZE_URL}?${params}`);
}
