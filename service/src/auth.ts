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
  await checkRates(env, [key], max);
}

/** `checkRate` for several keys in one query; the first one over its limit, in order, answers. */
async function checkRates(env: Env, keys: string[], max: number): Promise<void> {
  const { results } = await env.DB.prepare(
    "SELECT key, n, until FROM attempts WHERE key IN (SELECT value FROM json_each(?))",
  )
    .bind(JSON.stringify(keys))
    .all<{ key: string; n: number; until: number }>();
  for (const key of keys) {
    const row = results.find((r) => r.key === key);
    if (row && row.until > Date.now() && row.n >= max) throw rateLimited(row.until);
  }
}

export async function noteFailure(env: Env, key: string, windowMs: number): Promise<void> {
  await failureNote(env, key, windowMs).run();
}

function failureNote(env: Env, key: string, windowMs: number): D1PreparedStatement {
  const now = Date.now();
  return env.DB.prepare(
    `INSERT INTO attempts (key, n, until) VALUES (?, 1, ?)
     ON CONFLICT(key) DO UPDATE SET n = CASE WHEN until > ? THEN n + 1 ELSE 1 END,
       until = CASE WHEN until > ? THEN until ELSE ? END`,
  ).bind(key, now + windowMs, now, now, now + windowMs);
}

function failuresCleared(env: Env, key: string): D1PreparedStatement {
  return env.DB.prepare("DELETE FROM attempts WHERE key = ?").bind(key);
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
  if (!(await accountExists(env, account).first())) throw new HttpError(401, "auth_required");
  return account;
}

function accountExists(env: Env, account: string): D1PreparedStatement {
  return env.DB.prepare("SELECT 1 AS x FROM users WHERE id = ?").bind(account);
}

/**
 * `accountOf` and one read for that account, in one trip to the database. The read's rows are
 * given out only when the account is still there.
 */
export async function readAsAccount<T>(
  request: Request,
  env: Env,
  read: (account: string) => D1PreparedStatement,
): Promise<T[]> {
  const account = await claimedAccount(request, env);
  const [there, rows] = await env.DB.batch<T>([accountExists(env, account), read(account)]);
  if (!there!.results.length) throw new HttpError(401, "auth_required");
  return rows!.results;
}

/** `accountOf`, with the account's row: the one query answers both. */
async function signedInUser(request: Request, env: Env): Promise<UserRow> {
  const user = await userById(env, await claimedAccount(request, env));
  if (!user) throw new HttpError(401, "auth_required");
  return user;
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

type Pending = Awaited<ReturnType<typeof newSession>>;

/** Stores a session, only where its account exists. */
async function sessionInsert(env: Env, s: Pending): Promise<D1PreparedStatement> {
  return env.DB.prepare(
    "INSERT INTO sessions (sid, account, hash, expires) SELECT ?, id, ?, ? FROM users WHERE id = ?",
  ).bind(s.sid, await sha256(s.secret), Date.now() + REFRESH_MS, s.account);
}

/** What the device keeps of a stored session. */
function credentials(s: Pending) {
  return { token: s.token, refresh: `${s.sid}.${s.secret}` };
}

async function userById(env: Env, id: string): Promise<UserRow | null> {
  return env.DB.prepare("SELECT * FROM users WHERE id = ?").bind(id).first<UserRow>();
}

async function userByName(env: Env, username: string): Promise<UserRow | null> {
  return env.DB.prepare("SELECT * FROM users WHERE username_key = ?")
    .bind(username.toLowerCase())
    .first<UserRow>();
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
async function newPassword(env: Env, id: string, next: Credential, renewCode: boolean) {
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const hash = await hashed(next, salt);
  if (!renewCode) {
    const update = env.DB.prepare(
      "UPDATE users SET salt = ?, hash = ?, iterations = ? WHERE id = ?",
    ).bind(b64url(salt), hash, ITERATIONS, id);
    return { update, code: null };
  }
  const code = newRecoveryCode();
  const update = env.DB.prepare(
    "UPDATE users SET salt = ?, hash = ?, iterations = ?, recovery = ? WHERE id = ?",
  ).bind(b64url(salt), hash, ITERATIONS, await sha256(normalizeCode(code)), id);
  return { update, code };
}

export async function register(request: Request, env: Env): Promise<Response> {
  const body = await readJson(request);
  const username = str(body.username, 64).trim();
  if (username.length < 3) throw new HttpError(422, "validation", "too-short");
  if (!USERNAME.test(username)) throw new HttpError(422, "validation", "invalid");
  await checkUsername(env, username);
  const credential = newCredential(body.authKey, body.password);
  const ip = `signup:${clientAddress(request)}`;
  const key = username.toLowerCase();
  // Two reads side by side; a limited address is refused whatever the other one finds.
  const [, taken] = await Promise.all([
    checkRate(env, ip, 10),
    env.DB.prepare("SELECT 1 AS x FROM users WHERE username_key = ?").bind(key).first(),
  ]);
  if (taken) throw new HttpError(409, "username_taken");
  const id = crypto.randomUUID();
  const pending = await newSession(env, id);
  const salt = crypto.getRandomValues(new Uint8Array(16));
  const code = newRecoveryCode();
  const insert = env.DB.prepare(
    "INSERT INTO users (id, username, username_key, salt, hash, iterations, recovery, created) VALUES (?, ?, ?, ?, ?, ?, ?, ?) ON CONFLICT DO NOTHING",
  ).bind(
    id,
    username,
    key,
    b64url(salt),
    await hashed(credential, salt),
    ITERATIONS,
    await sha256(normalizeCode(code)),
    new Date().toISOString(),
  );
  // One transaction: an account without its first session could never be used, and its name would
  // stay taken.
  const [made] = await env.DB.batch([insert, await sessionInsert(env, pending)]);
  if (!made!.meta.changes) throw new HttpError(409, "username_taken");
  // Counted as it happens, so one address cannot fill the table with accounts.
  await noteFailure(env, ip, 60 * 60 * 1000);
  return json(
    { ...credentials(pending), user: publicUser({ id, username }), recoveryCode: code },
    201,
  );
}

export async function login(request: Request, env: Env): Promise<Response> {
  const body = await readJson(request);
  const username = str(body.username, 64).trim();
  const password = str(body.password, 400);
  const authKey = str(body.authKey, 100);
  if (!username || !(password || authKey)) throw new HttpError(401, "bad_credentials");
  const keys = [`login:ip:${clientAddress(request)}`, `login:user:${username.toLowerCase()}`];
  // The row is only used once the limits have let the request in.
  const [, row] = await Promise.all([checkRates(env, keys, 10), userByName(env, username)]);
  if (!(await proves(row, authKey, password)) || !row) {
    await env.DB.batch(keys.map((k) => failureNote(env, k, 10 * 60 * 1000)));
    throw new HttpError(401, "bad_credentials");
  }
  const pending = await newSession(env, row.id);
  const writes = keys.map((k) => failuresCleared(env, k));
  // The password proved an older account: keep the derived value from here on.
  if (authKey && !row.hash.startsWith(DERIVED))
    writes.push((await newPassword(env, row.id, newCredential(authKey, ""), false)).update);
  await env.DB.batch([...writes, await sessionInsert(env, pending)]);
  return json({ ...credentials(pending), user: publicUser(row) });
}

export async function recover(request: Request, env: Env): Promise<Response> {
  const body = await readJson(request);
  const username = str(body.username, 64).trim();
  const code = normalizeCode(str(body.recoveryCode, 80));
  const credential = newCredential(body.authKey, body.password || body.newPassword);
  const keys = [`recover:ip:${clientAddress(request)}`, `recover:user:${username.toLowerCase()}`];
  const [, row] = await Promise.all([checkRates(env, keys, 5), userByName(env, username)]);
  if (!row || !code || !sameText(await sha256(code), row.recovery)) {
    await env.DB.batch(keys.map((k) => failureNote(env, k, 60 * 60 * 1000)));
    throw new HttpError(401, "recovery_invalid");
  }
  const pending = await newSession(env, row.id);
  const fresh = await newPassword(env, row.id, credential, true);
  // One transaction: the new password never stands beside the old sessions.
  await env.DB.batch([
    ...keys.map((k) => failuresCleared(env, k)),
    fresh.update,
    // Everything signed in before is signed out: the code was needed because a password was lost.
    env.DB.prepare("DELETE FROM sessions WHERE account = ?").bind(row.id),
    await sessionInsert(env, pending),
  ]);
  return json({ ...credentials(pending), user: publicUser(row), recoveryCode: fresh.code });
}

export async function refresh(request: Request, env: Env): Promise<Response> {
  const body = await readJson(request);
  const [sid, secret] = str(body.refresh, 200).split(".");
  if (!sid || !secret) throw new HttpError(401, "refresh_invalid");
  // The account's name comes with the session, so a renewal reads once.
  const row = await env.DB.prepare(
    `SELECT s.account, s.hash, s.prev_hash, s.expires, u.id AS user_id, u.username
     FROM sessions s LEFT JOIN users u ON u.id = s.account WHERE s.sid = ?`,
  )
    .bind(sid)
    .first<{
      account: string;
      hash: string;
      prev_hash: string | null;
      expires: number;
      user_id: string | null;
      username: string | null;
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
  if (!row.user_id || row.username === null) throw new HttpError(401, "refresh_invalid");
  const user = { id: row.user_id, username: row.username };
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
  const user = await signedInUser(request, env);
  const account = user.id;
  const body = await readJson(request);
  const [sid, secret] = str(body.refresh, 200).split(".");
  const key = `device:${account}`;
  // Read side by side with the session; what it says is only answered to a session that holds.
  const limited = checkRate(env, key, 10).then(
    () => null,
    (e: unknown) => ({ e }),
  );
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
  const over = await limited;
  if (over) throw over.e;
  const pending = await newSession(env, account);
  await env.DB.batch([await sessionInsert(env, pending), failureNote(env, key, 60 * 60 * 1000)]);
  return json({ ...credentials(pending), user: publicUser(user) }, 201);
}

export async function me(request: Request, env: Env): Promise<Response> {
  return json({ user: publicUser(await signedInUser(request, env)) });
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
  const row = await signedInUser(request, env);
  const account = row.id;
  const body = await readJson(request);
  const next = newCredential(body.newAuthKey, body.newPassword);
  const key = `login:user:${row.username_key}`;
  await checkRate(env, key, 10);
  if (!(await proves(row, str(body.oldAuthKey, 100), str(body.oldPassword, 400)))) {
    await noteFailure(env, key, 10 * 60 * 1000);
    throw new HttpError(401, "bad_credentials");
  }
  await (await newPassword(env, account, next, false)).update.run();
  return json({ ok: true });
}

/**
 * Deletes the signed-in account and everything kept for it, at once and for good. It takes the
 * password again: a device left signed in is not enough. A wrong one answers 403, not 401, which
 * the apps would read as an ended session.
 */
export async function deleteAccount(request: Request, env: Env): Promise<Response> {
  const row = await signedInUser(request, env);
  const account = row.id;
  const body = await readJson(request);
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
