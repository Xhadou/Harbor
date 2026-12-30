import { log } from "./log";
import { checkUsername } from "./moderation";
import { accountRemoval, reportRemoval } from "./removal";
import {
  type Env,
  HttpError,
  b64url,
  fromB64url,
  json,
  randomToken,
  rateLimited,
  readJson,
  sameText,
  sha256,
  sign,
  str,
  verify,
} from "./util";

const ACCESS_MS = 60 * 60 * 1000;
const REFRESH_MS = 120 * 24 * 60 * 60 * 1000;
/** Workers allow at most 100,000 for PBKDF2. */
const ITERATIONS = 100_000;
const enc = new TextEncoder();

type UserRow = {
  id: string;
  username: string;
  username_key: string;
  salt: string;
  hash: string;
  iterations: number;
  recovery: string;
  created: string;
};

/** The user object the apps read (src/lib/theme-auth.ts `RawUser`). */
export function publicUser(row: Pick<UserRow, "id" | "username">) {
  return {
    id: row.id,
    username: row.username,
    avatar: null,
    handle: row.username.toLowerCase(),
    handleAuto: true,
    handleChangeAvailableAt: null,
    verified: false,
    stremioLinked: false,
    discordLinkMethod: null,
    discordUsername: null,
    badges: [] as string[],
  };
}

async function derive(password: string, salt: Uint8Array, iterations: number): Promise<string> {
  const key = await crypto.subtle.importKey("raw", enc.encode(password), "PBKDF2", false, [
    "deriveBits",
  ]);
  const bits = await crypto.subtle.deriveBits(
    { name: "PBKDF2", hash: "SHA-256", salt, iterations },
    key,
    256,
  );
  return b64url(new Uint8Array(bits));
}

// ------------------------------------------------------------------ limits

export function clientAddress(request: Request): string {
  return request.headers.get("CF-Connecting-IP") ?? "unknown";
}

/** At most `max` failures per `windowMs` for one key; the next one waits for the window to end. */
export async function checkRate(env: Env, key: string, max: number): Promise<void> {
  const row = await env.DB.prepare("SELECT n, until FROM attempts WHERE key = ?")
    .bind(key)
    .first<{ n: number; until: number }>();
  if (row && row.until > Date.now() && row.n >= max) throw rateLimited(row.until);
}

export async function noteFailure(env: Env, key: string, windowMs: number): Promise<void> {
  const now = Date.now();
  await env.DB.prepare(
    `INSERT INTO attempts (key, n, until) VALUES (?, 1, ?)
     ON CONFLICT(key) DO UPDATE SET n = CASE WHEN until > ? THEN n + 1 ELSE 1 END,
       until = CASE WHEN until > ? THEN until ELSE ? END`,
  )
    .bind(key, now + windowMs, now, now, now + windowMs)
    .run();
}

async function clearFailures(env: Env, key: string): Promise<void> {
  await env.DB.prepare("DELETE FROM attempts WHERE key = ?").bind(key).run();
}

// ------------------------------------------------------------------ tokens

let warnedNoKey = false;

/** The signing key; without one nothing can be signed or checked, so every token call stops here. */
function tokenKey(env: Env): string {
  if (env.TOKEN_KEY) return env.TOKEN_KEY;
  if (!warnedNoKey) {
    warnedNoKey = true;
    log("error", {
      event: "config",
      message: "TOKEN_KEY is not set; sign-in is unavailable (wrangler secret put TOKEN_KEY)",
    });
  }
  throw new HttpError(500, "server_misconfigured");
}

export async function accessToken(env: Env, account: string, sid: string): Promise<string> {
  const key = tokenKey(env);
  const payload = b64url(
    enc.encode(JSON.stringify({ a: account, s: sid, e: Date.now() + ACCESS_MS })),
  );
  return `v1.${payload}.${await sign(key, `v1.${payload}`)}`;
}

/**
 * The account a request is signed in as; 401 when the token is absent, forged or past its end, or
 * the account has been deleted: a token lives for an hour, and a device still holding one would
 * otherwise go on storing things for an account that is gone.
 */
export async function accountOf(request: Request, env: Env): Promise<string> {
  const account = await claimedAccount(request, env);
  const row = await env.DB.prepare("SELECT 1 AS x FROM users WHERE id = ?").bind(account).first();
  if (!row) throw new HttpError(401, "auth_required");
  return account;
}

async function claimedAccount(request: Request, env: Env): Promise<string> {
  const key = tokenKey(env);
  const header = request.headers.get("Authorization") ?? "";
  const token = header.startsWith("Bearer ") ? header.slice(7).trim() : "";
  const parts = token.split(".");
  if (parts.length !== 3 || parts[0] !== "v1") throw new HttpError(401, "auth_required");
  if (!(await verify(key, `v1.${parts[1]}`, parts[2]))) throw new HttpError(401, "auth_required");
  try {
    const claim = JSON.parse(new TextDecoder().decode(fromB64url(parts[1]))) as {
      a?: unknown;
      e?: unknown;
    };
    if (typeof claim.a === "string" && typeof claim.e === "number" && claim.e > Date.now())
      return claim.a;
  } catch {
    /* falls through */
  }
  throw new HttpError(401, "auth_required");
}

/** A session's credentials, signed before anything is stored so a missing key leaves no rows. */
async function newSession(env: Env, account: string) {
  const sid = randomToken(12);
  const secret = randomToken(32);
  return { sid, secret, account, token: await accessToken(env, account, sid) };
}

async function storeSession(env: Env, s: Awaited<ReturnType<typeof newSession>>) {
  await env.DB.prepare("INSERT INTO sessions (sid, account, hash, expires) VALUES (?, ?, ?, ?)")
    .bind(s.sid, s.account, await sha256(s.secret), Date.now() + REFRESH_MS)
    .run();
  return { token: s.token, refresh: `${s.sid}.${s.secret}` };
}

async function openSession(env: Env, account: string) {
  return storeSession(env, await newSession(env, account));
}

async function userById(env: Env, id: string): Promise<UserRow | null> {
  return env.DB.prepare("SELECT * FROM users WHERE id = ?").bind(id).first<UserRow>();
}

// ------------------------------------------------------------------ account

const USERNAME = /^[A-Za-z0-9][A-Za-z0-9_.-]{2,31}$/;

function newRecoveryCode(): string {
  // 20 letters and digits without look-alikes, shown in groups of five.
  const alphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
  const raw = crypto.getRandomValues(new Uint8Array(20));
  const chars = [...raw].map((b) => alphabet[b % alphabet.length]);
  return [0, 5, 10, 15].map((i) => chars.slice(i, i + 5).join("")).join("-");
}

function normalizeCode(code: string): string {
  return code.toUpperCase().replace(/[^A-Z0-9]/g, "");
}

function checkPassword(password: string): void {
  if (password.length < 8) throw new HttpError(422, "validation", "password_too_short");
  if (password.length > 200) throw new HttpError(422, "validation", "max-length");
}

/**
 * Apps send a value derived from the password on the device (account/password-keys.ts), so
 * the password never arrives here. An account set up that way has this before its hash;
 * older apps send the password itself, and accounts they made have the bare hash.
 */
const DERIVED = "k1.";
/** 32 bytes as base64url. */
const AUTH_KEY = /^[A-Za-z0-9_-]{43}$/;

type Credential = { secret: string; derived: boolean };

/** A new sign-in secret from a request: the derived value when it sends one. */
function newCredential(authKey: unknown, password: unknown): Credential {
  const key = str(authKey, 100);
  if (key) {
    if (!AUTH_KEY.test(key)) throw new HttpError(422, "validation", "invalid");
    return { secret: key, derived: true };
  }
  const plain = str(password, 400);
  checkPassword(plain);
  return { secret: plain, derived: false };
}

async function hashed(c: Credential, salt: Uint8Array): Promise<string> {
  const hash = await derive(c.secret, salt, ITERATIONS);
  return c.derived ? DERIVED + hash : hash;
}

/**
 * Whether the request proves the account's password. It must send what the account keeps;
 * the codes tell an app which that is.
 */
async function proves(row: UserRow | null, authKey: string, password: string): Promise<boolean> {
  const derived = !row || row.hash.startsWith(DERIVED);
  if (row && derived && !authKey) throw new HttpError(409, "update_required");
  if (row && !derived && !password) throw new HttpError(409, "password_upgrade");
  // Unknown names cost the same work, so the answer time does not say which names exist.
  const salt = row ? fromB64url(row.salt) : new Uint8Array(16);
  const got = await derive(
    derived ? authKey || password : password,
    salt,
    row?.iterations ?? ITERATIONS,
  );
  return !!row && sameText(got, derived ? row.hash.slice(DERIVED.length) : row.hash);
}

/** Sets a new password; with `renewCode` the recovery code is replaced too and returned. */
async function storeCredentials(env: Env, id: string, next: Credential, renewCode: boolean) {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const hash = await hashed(next, salt);
  if (!renewCode) {
    await env.DB.prepare("UPDATE users SET salt = ?, hash = ?, iterations = ? WHERE id = ?")
      .bind(b64url(salt), hash, ITERATIONS, id)
      .run();
    return null;
  }
  const code = newRecoveryCode();
  await env.DB.prepare(
    "UPDATE users SET salt = ?, hash = ?, iterations = ?, recovery = ? WHERE id = ?",
  )
    .bind(b64url(salt), hash, ITERATIONS, await sha256(normalizeCode(code)), id)
    .run();
  return code;
}

export async function register(request: Request, env: Env): Promise<Response> {
  const body = await readJson(request);
  const username = str(body.username, 64).trim();
  if (username.length < 3) throw new HttpError(422, "validation", "too-short");
  if (!USERNAME.test(username)) throw new HttpError(422, "validation", "invalid");
  await checkUsername(env, username);
  const credential = newCredential(body.authKey, body.password);
  const ip = `signup:${clientAddress(request)}`;
  await checkRate(env, ip, 10);
  const key = username.toLowerCase();
  const taken = await env.DB.prepare("SELECT 1 AS x FROM users WHERE username_key = ?")
    .bind(key)
    .first();
  if (taken) throw new HttpError(409, "username_taken");
  const id = crypto.randomUUID();
  const pending = await newSession(env, id);
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const code = newRecoveryCode();
  const insert = await env.DB.prepare(
    "INSERT INTO users (id, username, username_key, salt, hash, iterations, recovery, created) VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
  )
    .bind(
      id,
      username,
      key,
      b64url(salt),
      await hashed(credential, salt),
      ITERATIONS,
      await sha256(normalizeCode(code)),
      new Date().toISOString(),
    )
    .run();
  if (!insert.meta.changes) throw new HttpError(409, "username_taken");
  let session;
  try {
    session = await storeSession(env, pending);
  } catch (e) {
    // Without a session the new account could never be used, and its name would stay taken.
    await env.DB.prepare("DELETE FROM users WHERE id = ?").bind(id).run();
    throw e;
  }
  // Counted as it happens, so one address cannot fill the table with accounts.
  await noteFailure(env, ip, 60 * 60 * 1000);
  return json({ ...session, user: publicUser({ id, username }), recoveryCode: code }, 201);
}

export async function login(request: Request, env: Env): Promise<Response> {
  const body = await readJson(request);
  const username = str(body.username, 64).trim();
  const password = str(body.password, 400);
  const authKey = str(body.authKey, 100);
  if (!username || !(password || authKey)) throw new HttpError(401, "bad_credentials");
  const keys = [`login:ip:${clientAddress(request)}`, `login:user:${username.toLowerCase()}`];
  for (const k of keys) await checkRate(env, k, 10);
  const row = await env.DB.prepare("SELECT * FROM users WHERE username_key = ?")
    .bind(username.toLowerCase())
    .first<UserRow>();
  if (!(await proves(row, authKey, password)) || !row) {
    for (const k of keys) await noteFailure(env, k, 10 * 60 * 1000);
    throw new HttpError(401, "bad_credentials");
  }
  for (const k of keys) await clearFailures(env, k);
  // The password proved an older account: keep the derived value from here on.
  if (authKey && !row.hash.startsWith(DERIVED))
    await storeCredentials(env, row.id, newCredential(authKey, ""), false);
  const session = await openSession(env, row.id);
  return json({ ...session, user: publicUser(row) });
}

export async function recover(request: Request, env: Env): Promise<Response> {
  const body = await readJson(request);
  const username = str(body.username, 64).trim();
  const code = normalizeCode(str(body.recoveryCode, 80));
  const credential = newCredential(body.authKey, body.password || body.newPassword);
  const keys = [`recover:ip:${clientAddress(request)}`, `recover:user:${username.toLowerCase()}`];
  for (const k of keys) await checkRate(env, k, 5);
  const row = await env.DB.prepare("SELECT * FROM users WHERE username_key = ?")
    .bind(username.toLowerCase())
    .first<UserRow>();
  if (!row || !code || !sameText(await sha256(code), row.recovery)) {
    for (const k of keys) await noteFailure(env, k, 60 * 60 * 1000);
    throw new HttpError(401, "recovery_invalid");
  }
  for (const k of keys) await clearFailures(env, k);
  const pending = await newSession(env, row.id);
  const fresh = await storeCredentials(env, row.id, credential, true);
  // Everything signed in before is signed out: the code was needed because a password was lost.
  await env.DB.prepare("DELETE FROM sessions WHERE account = ?").bind(row.id).run();
  const session = await storeSession(env, pending);
  return json({ ...session, user: publicUser(row), recoveryCode: fresh });
}

export async function refresh(request: Request, env: Env): Promise<Response> {
  const body = await readJson(request);
  const [sid, secret] = str(body.refresh, 200).split(".");
  if (!sid || !secret) throw new HttpError(401, "refresh_invalid");
  const row = await env.DB.prepare("SELECT * FROM sessions WHERE sid = ?").bind(sid).first<{
    sid: string;
    account: string;
    hash: string;
    prev_hash: string | null;
    expires: number;
  }>();
  if (!row || row.expires < Date.now()) throw new HttpError(401, "refresh_invalid");
  const given = await sha256(secret);
  const current = sameText(given, row.hash);
  // A renewal's answer can be lost on the way back (a laptop asleep again, a TV off the network),
  // and the device may not try again for days. So the replaced credential works for as long as
  // the one that replaced it has not been used; using it makes it the previous one below.
  const previous = !!row.prev_hash && sameText(given, row.prev_hash);
  if (!current && !previous) {
    // A credential that was already replaced: the session is not trusted any more.
    await env.DB.prepare("DELETE FROM sessions WHERE sid = ?").bind(sid).run();
    throw new HttpError(401, "refresh_invalid");
  }
  const user = await userById(env, row.account);
  if (!user) throw new HttpError(401, "refresh_invalid");
  const token = await accessToken(env, row.account, sid);
  const fresh = randomToken(32);
  // A retry with the previous credential also gets a fresh one and stays the previous one; the
  // unused one from the lost answer is dropped.
  const prevHash = current ? row.hash : row.prev_hash;
  const r = await env.DB.prepare(
    "UPDATE sessions SET hash = ?, prev_hash = ?, expires = ? WHERE sid = ? AND hash = ?",
  )
    .bind(await sha256(fresh), prevHash, Date.now() + REFRESH_MS, sid, row.hash)
    .run();
  // Another renewal changed the session first; the credential made here was never stored.
  if (!r.meta.changes) throw new HttpError(409, "refresh_conflict");
  return json({ token, refresh: `${sid}.${fresh}`, user: publicUser(user) });
}

/**
 * A session of its own for another device of this account: a phone signs a TV in without the
 * password (src/handover-page.ts and the phone apps' TV setup). The access token alone is not
 * enough: it lives for an hour, and with it a lasting session could be made from a leaked one.
 */
export async function sessionForDevice(request: Request, env: Env): Promise<Response> {
  const account = await accountOf(request, env);
  const body = await readJson(request);
  const [sid, secret] = str(body.refresh, 200).split(".");
  const row =
    sid && secret
      ? await env.DB.prepare("SELECT account, hash, prev_hash, expires FROM sessions WHERE sid = ?")
          .bind(sid)
          .first<{ account: string; hash: string; prev_hash: string | null; expires: number }>()
      : null;
  const given = await sha256(secret ?? "");
  // The replaced secret counts too, as in a renewal: the token may just have been renewed.
  const holds =
    !!row &&
    row.account === account &&
    row.expires > Date.now() &&
    (sameText(given, row.hash) || (!!row.prev_hash && sameText(given, row.prev_hash)));
  if (!holds) throw new HttpError(401, "refresh_invalid");
  const key = `device:${account}`;
  await checkRate(env, key, 10);
  const user = await userById(env, account);
  if (!user) throw new HttpError(401, "auth_required");
  const session = await openSession(env, account);
  await noteFailure(env, key, 60 * 60 * 1000);
  return json({ ...session, user: publicUser(user) }, 201);
}

export async function me(request: Request, env: Env): Promise<Response> {
  const user = await userById(env, await accountOf(request, env));
  if (!user) throw new HttpError(401, "auth_required");
  return json({ user: publicUser(user) });
}

export async function logout(request: Request, env: Env): Promise<Response> {
  const key = tokenKey(env);
  const header = request.headers.get("Authorization") ?? "";
  const parts = header.slice(7).trim().split(".");
  try {
    const claim = JSON.parse(new TextDecoder().decode(fromB64url(parts[1]))) as { s?: unknown };
    if (typeof claim.s === "string" && (await verify(key, `v1.${parts[1]}`, parts[2]))) {
      await env.DB.prepare("DELETE FROM sessions WHERE sid = ?").bind(claim.s).run();
    }
  } catch {
    /* nothing to end */
  }
  return json({ ok: true });
}

export async function changePassword(request: Request, env: Env): Promise<Response> {
  const account = await accountOf(request, env);
  const body = await readJson(request);
  const next = newCredential(body.newAuthKey, body.newPassword);
  const row = await userById(env, account);
  if (!row) throw new HttpError(401, "auth_required");
  const key = `login:user:${row.username_key}`;
  await checkRate(env, key, 10);
  if (!(await proves(row, str(body.oldAuthKey, 100), str(body.oldPassword, 400)))) {
    await noteFailure(env, key, 10 * 60 * 1000);
    throw new HttpError(401, "bad_credentials");
  }
  await storeCredentials(env, account, next, false);
  return json({ ok: true });
}

/**
 * Deletes the signed-in account and everything kept for it, at once and for good. It takes the
 * password again: a device left signed in is not enough. A wrong one answers 403, not 401, which
 * the apps would read as an ended session.
 */
export async function deleteAccount(request: Request, env: Env): Promise<Response> {
  const account = await accountOf(request, env);
  const body = await readJson(request);
  const row = await userById(env, account);
  if (!row) throw new HttpError(401, "auth_required");
  const key = `login:user:${row.username_key}`;
  await checkRate(env, key, 10);
  if (!(await proves(row, str(body.authKey, 100), str(body.password, 400)))) {
    await noteFailure(env, key, 10 * 60 * 1000);
    throw new HttpError(403, "bad_credentials");
  }
  await env.DB.batch([
    ...reportRemoval(env, account, row.username_key),
    ...accountRemoval(env, account),
  ]);
  return json({ ok: true });
}
