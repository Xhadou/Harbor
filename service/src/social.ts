import { accountOf } from "./auth";
import { checkText } from "./moderation";
import {
  type Env,
  HttpError,
  b64url,
  fromB64url,
  json,
  randomToken,
  rateLimited,
  readJson,
} from "./util";

/**
 * Public profile pages, presence and friends. A person's page is their username. Only what the
 * apps' profile page shows is kept; everything is text with fixed limits, and pictures are
 * only accepted from known image hosts.
 */
const ONLINE_MS = 15 * 60 * 1000;
const WATCHING_MS = 10 * 60 * 1000;
const PRESENCE = new Set(["online", "away", "dnd", "offline"]);
const FRIEND_VISIBILITY = new Set(["everyone", "friends", "only_me"]);
const ACTIVITY_KINDS = new Set(["watched", "finished", "rated", "favorited", "imported"]);
const POSTER_HOSTS = [
  "image.tmdb.org",
  "metahub.space",
  "media-amazon.com",
  "kitsu.app",
  "kitsu.io",
  "myanimelist.net",
  "anilist.co",
  "fanart.tv",
  "thetvdb.com",
  "simkl.in",
  "simkl.com",
];
const MAX_AVATAR = 128 * 1024;

type UserRow = { id: string; username: string; username_key: string; created: string };
type ProfileRow = {
  account: string;
  alias: string | null;
  slogan: string | null;
  description: string | null;
  location: string | null;
  pronouns: string | null;
  presence: string;
  seen: number;
  watching: string | null;
  watching_at: number;
  stats: string | null;
  prefs: string | null;
  /** Whether a picture is stored; the picture itself is only read to serve it (`serveAvatar`). */
  has_avatar: number;
  avatar_at: number;
  /** Whether moderation hides the account; read here so a page needs no query of its own for it. */
  hidden: number;
};
const PROFILE_COLUMNS =
  "account, alias, slogan, description, location, pronouns, presence, seen, watching, watching_at, stats, prefs, avatar IS NOT NULL AS has_avatar, avatar_at, COALESCE((SELECT m.hidden FROM moderation m WHERE m.account = profiles.account), 0) AS hidden";
type Prefs = {
  private?: boolean;
  shareActivity?: boolean;
  friendsVisibility?: string;
  statLayout?: { hidden?: string[] };
  cardLayout?: { order?: string[]; hidden?: string[] };
};
type Stats = {
  watched?: number;
  moviesWatched?: number;
  episodesWatched?: number;
  minutesWatched?: number;
};

const CONTROL = new RegExp(
  "[\\u0000-\\u001f\\u007f\\u200e\\u200f\\u202a-\\u202e\\u2066-\\u2069]",
  "g",
);
const clean = (value: unknown, max: number): string =>
  typeof value === "string" ? value.replace(CONTROL, "").trim().slice(0, max) : "";

function parse<T>(text: string | null): T {
  if (!text) return {} as T;
  try {
    return JSON.parse(text) as T;
  } catch {
    return {} as T;
  }
}

function safePoster(value: unknown): string | undefined {
  if (typeof value !== "string" || value.length > 300) return undefined;
  try {
    const url = new URL(value);
    if (url.protocol !== "https:") return undefined;
    const host = url.hostname.toLowerCase();
    return POSTER_HOSTS.some((h) => host === h || host.endsWith(`.${h}`))
      ? url.toString()
      : undefined;
  } catch {
    return undefined;
  }
}

function count(value: unknown): number | undefined {
  return typeof value === "number" && Number.isFinite(value) && value >= 0 && value <= 10_000_000
    ? Math.floor(value)
    : undefined;
}

async function optionalAccount(request: Request, env: Env): Promise<string | null> {
  if (!request.headers.get("Authorization")) return null;
  try {
    return await accountOf(request, env);
  } catch {
    return null;
  }
}

async function userByHandle(env: Env, handle: string): Promise<UserRow | null> {
  return env.DB.prepare(
    "SELECT id, username, username_key, created FROM users WHERE username_key = ?",
  )
    .bind(decodeURIComponent(handle).trim().toLowerCase())
    .first<UserRow>();
}

/**
 * The account a handle names, for someone acting on it. A hidden account answers exactly like a
 * handle nobody has (404 not_found), so its username cannot be found out; it still reaches itself.
 */
async function visibleUser(env: Env, handle: string, viewer: string): Promise<UserRow> {
  const user = await userByHandle(env, handle);
  if (!user || (user.id !== viewer && (await isHidden(env, user.id))))
    throw new HttpError(404, "not_found");
  return user;
}

async function userById(env: Env, id: string): Promise<UserRow | null> {
  return env.DB.prepare("SELECT id, username, username_key, created FROM users WHERE id = ?")
    .bind(id)
    .first<UserRow>();
}

async function isHidden(env: Env, account: string): Promise<boolean> {
  const row = await env.DB.prepare("SELECT hidden FROM moderation WHERE account = ?")
    .bind(account)
    .first<{ hidden: number }>();
  return row?.hidden === 1;
}

async function profileOf(env: Env, account: string): Promise<ProfileRow> {
  const select = `SELECT ${PROFILE_COLUMNS} FROM profiles WHERE account = ?`;
  const row = await env.DB.prepare(select).bind(account).first<ProfileRow>();
  if (row) return row;
  await env.DB.prepare("INSERT OR IGNORE INTO profiles (account) SELECT id FROM users WHERE id = ?")
    .bind(account)
    .run();
  return (await env.DB.prepare(select).bind(account).first<ProfileRow>()) as ProfileRow;
}

async function touch(env: Env, account: string): Promise<void> {
  await env.DB.prepare(
    "INSERT INTO profiles (account, seen) SELECT id, ? FROM users WHERE id = ? ON CONFLICT(account) DO UPDATE SET seen = excluded.seen",
  )
    .bind(Date.now(), account)
    .run();
}

/** A rolling daily counter, so one account cannot hammer the endpoints that write. */
async function allow(env: Env, key: string, limit: number, windowMs: number): Promise<void> {
  const now = Date.now();
  const bucket = `social:${key}:${Math.floor(now / windowMs)}`;
  await env.DB.prepare(
    "INSERT INTO attempts (key, n, until) VALUES (?, 1, ?) ON CONFLICT(key) DO UPDATE SET n = n + 1",
  )
    .bind(bucket, now + windowMs)
    .run();
  const row = await env.DB.prepare("SELECT n FROM attempts WHERE key = ?")
    .bind(bucket)
    .first<{ n: number }>();
  if ((row?.n ?? 0) > limit) throw rateLimited((Math.floor(now / windowMs) + 1) * windowMs);
}

/**
 * The link to a picture, left out when there is none or the account is hidden: the picture route
 * refuses a hidden account, so its own page must not point at it. The picture stays stored.
 */
function avatarUrl(
  request: Request,
  handle: string,
  hasAvatar: boolean,
  version: number,
  hidden: boolean,
): string | undefined {
  if (!hasAvatar || hidden) return undefined;
  return `${new URL(request.url).origin}/themes/api/social/avatar/${encodeURIComponent(handle)}?v=${version}`;
}

type Edge = { id: string; a: string; b: string; status: string };

async function edgeBetween(env: Env, x: string, y: string): Promise<Edge | null> {
  return env.DB.prepare(
    "SELECT id, a, b, status FROM friends WHERE (a = ? AND b = ?) OR (a = ? AND b = ?)",
  )
    .bind(x, y, y, x)
    .first<Edge>();
}

async function friendCount(env: Env, account: string): Promise<number> {
  const row = await env.DB.prepare(
    `SELECT count(*) AS n FROM friends f
     LEFT JOIN moderation m ON m.account = CASE WHEN f.a = ?1 THEN f.b ELSE f.a END
     WHERE f.status = 'friends' AND (f.a = ?1 OR f.b = ?1) AND ${NOT_HIDDEN}`,
  )
    .bind(account)
    .first<{ n: number }>();
  return row?.n ?? 0;
}

function presenceOf(
  profile: Pick<ProfileRow, "presence" | "seen">,
  now: number,
): { presence: string; online: boolean } {
  const fresh = now - profile.seen < ONLINE_MS;
  const presence = fresh && PRESENCE.has(profile.presence) ? profile.presence : "offline";
  return { presence, online: presence !== "offline" };
}

async function summary(
  request: Request,
  env: Env,
  user: UserRow,
  viewer: string | null,
): Promise<Record<string, unknown>> {
  const profile = await profileOf(env, user.id);
  const prefs = parse<Prefs>(profile.prefs);
  const owner = viewer === user.id;
  const edge = viewer && !owner ? await edgeBetween(env, viewer, user.id) : null;
  const friendStatus = owner
    ? undefined
    : !edge
      ? "none"
      : edge.status === "friends"
        ? "friends"
        : edge.a === viewer
          ? "outgoing"
          : "incoming";
  const handle = user.username_key;
  const alias = profile.alias || user.username;
  const hidden = prefs.private === true && !owner && friendStatus !== "friends";
  const stats = parse<Stats>(profile.stats);
  const now = Date.now();
  const { presence, online } = presenceOf(profile, now);
  const watched = stats.watched ?? 0;
  const minutes = stats.minutesWatched ?? 0;
  const xp = watched * 10 + Math.floor(minutes / 60) * 5;
  const level = 1 + Math.floor(Math.sqrt(xp / 40));
  const base = {
    handle,
    alias,
    avatarUrl: avatarUrl(
      request,
      handle,
      profile.has_avatar === 1,
      profile.avatar_at,
      profile.hidden === 1,
    ),
    verified: false,
    featured: false,
    level: hidden ? 1 : level,
    xp: hidden ? 0 : xp,
    xpToNext: hidden ? 40 : level * level * 40 - xp,
    online: hidden ? false : online,
    memberSince: user.created,
    isOwner: owner,
    friendStatus,
    friendEdgeId: edge?.id,
    private: prefs.private === true,
    shareActivity: sharesActivity(prefs),
    friendsVisibility: FRIEND_VISIBILITY.has(prefs.friendsVisibility ?? "")
      ? prefs.friendsVisibility
      : "everyone",
  };
  const activityPublic = !hidden && sharesActivity(prefs);
  const visibility = base.friendsVisibility;
  const friendsPublic =
    !hidden &&
    (owner ||
      visibility === "everyone" ||
      (visibility === "friends" && friendStatus === "friends"));
  if (hidden) {
    return {
      ...base,
      activityPublic,
      friendsPublic,
      counts: { watched: 0, friends: 0, badges: 0, hoursWatched: 0 },
    };
  }
  // What is on right now is for friends too, and for visitors only once activity is shared.
  const watching =
    now - profile.watching_at < WATCHING_MS &&
    (owner || friendStatus === "friends" || sharesActivity(prefs))
      ? parse<Record<string, unknown>>(profile.watching)
      : null;
  return {
    ...base,
    activityPublic,
    friendsPublic,
    presence,
    slogan: profile.slogan || undefined,
    description: profile.description || undefined,
    location: profile.location || undefined,
    pronouns: profile.pronouns || undefined,
    watching: watching && Object.keys(watching).length ? watching : undefined,
    counts: {
      watched,
      moviesWatched: stats.moviesWatched,
      episodesWatched: stats.episodesWatched,
      friends: await friendCount(env, user.id),
      badges: 0,
      hoursWatched: Math.floor(minutes / 60),
      minutesWatched: minutes,
    },
    statLayout: prefs.statLayout,
    cardLayout: prefs.cardLayout,
  };
}

function layout(value: unknown, keys: string[]): Record<string, string[]> | undefined {
  if (!value || typeof value !== "object") return undefined;
  const out: Record<string, string[]> = {};
  for (const key of keys) {
    const list = (value as Record<string, unknown>)[key];
    if (Array.isArray(list))
      out[key] = list
        .filter((x): x is string => typeof x === "string" && x.length <= 40)
        .slice(0, 40);
  }
  return out;
}

function watchingPayload(value: unknown): Record<string, unknown> | null {
  if (!value || typeof value !== "object") return null;
  const w = value as Record<string, unknown>;
  const kind = w.kind === "party" ? "party" : w.kind === "watching" ? "watching" : null;
  if (!kind) return null;
  const out: Record<string, unknown> = { kind };
  const title = clean(w.title, 120);
  if (title) out.title = title;
  const metaId = clean(w.metaId, 64);
  if (metaId) out.metaId = metaId;
  const metaType = clean(w.metaType, 16);
  if (metaType) out.metaType = metaType;
  const sub = clean(w.sub, 60);
  if (sub) out.sub = sub;
  const poster = safePoster(w.posterUrl);
  if (poster) out.posterUrl = poster;
  const party = count(w.partySize);
  if (party && party <= 50) out.partySize = party;
  if (w.paused === true) out.paused = true;
  for (const key of ["startedAt", "positionSec", "positionAt", "durationSec"]) {
    const n = w[key];
    if (typeof n === "number" && Number.isFinite(n) && n >= 0 && n < 4e12) out[key] = Math.floor(n);
  }
  return out;
}

async function patchProfile(request: Request, env: Env, account: string): Promise<Response> {
  const body = await readJson(request);
  await allow(env, `patch:${account}`, 600, 24 * 3600 * 1000);
  await checkText(
    env,
    ...["alias", "displayName", "slogan", "description", "location", "pronouns"].map((k) =>
      typeof body[k] === "string" ? (body[k] as string) : "",
    ),
  );
  const current = await profileOf(env, account);
  const prefs = parse<Prefs>(current.prefs);
  const text = (
    key: string,
    field: "alias" | "slogan" | "description" | "location" | "pronouns",
    max: number,
    sets: string[],
    binds: unknown[],
  ) => {
    if (typeof body[key] === "string") {
      sets.push(`${field} = ?`);
      binds.push(clean(body[key], max) || null);
    }
  };
  const sets: string[] = ["seen = ?"];
  const binds: unknown[] = [Date.now()];
  text("alias", "alias", 32, sets, binds);
  if (typeof body.displayName === "string" && typeof body.alias !== "string") {
    sets.push("alias = ?");
    binds.push(clean(body.displayName, 32) || null);
  }
  text("slogan", "slogan", 120, sets, binds);
  text("description", "description", 500, sets, binds);
  text("location", "location", 48, sets, binds);
  text("pronouns", "pronouns", 24, sets, binds);
  if (typeof body.presence === "string" && PRESENCE.has(body.presence)) {
    sets.push("presence = ?");
    binds.push(body.presence);
  }
  if ("watching" in body) {
    const watching = watchingPayload(body.watching);
    sets.push("watching = ?", "watching_at = ?");
    binds.push(watching ? JSON.stringify(watching) : null, watching ? Date.now() : 0);
  }
  let changedPrefs = false;
  if (typeof body.private === "boolean") ((prefs.private = body.private), (changedPrefs = true));
  if (typeof body.shareActivity === "boolean")
    ((prefs.shareActivity = body.shareActivity), (changedPrefs = true));
  if (typeof body.friendsVisibility === "string" && FRIEND_VISIBILITY.has(body.friendsVisibility)) {
    prefs.friendsVisibility = body.friendsVisibility;
    changedPrefs = true;
  }
  const stat = layout(body.statLayout, ["hidden"]);
  if (stat) ((prefs.statLayout = stat), (changedPrefs = true));
  const card = layout(body.cardLayout, ["order", "hidden"]);
  if (card) ((prefs.cardLayout = card), (changedPrefs = true));
  if (changedPrefs) {
    sets.push("prefs = ?");
    binds.push(JSON.stringify(prefs));
  }
  await profileOf(env, account);
  await env.DB.prepare(`UPDATE profiles SET ${sets.join(", ")} WHERE account = ?`)
    .bind(...binds, account)
    .run();
  const user = (await userById(env, account)) as UserRow;
  return json(await summary(request, env, user, account));
}

async function postStats(request: Request, env: Env, account: string): Promise<Response> {
  const body = await readJson(request);
  await allow(env, `stats:${account}`, 200, 24 * 3600 * 1000);
  const current = await profileOf(env, account);
  const stats = parse<Stats>(current.stats);
  for (const key of ["watched", "moviesWatched", "episodesWatched", "minutesWatched"] as const) {
    const n = count(body[key]);
    if (n !== undefined) stats[key] = n;
  }
  await env.DB.prepare("UPDATE profiles SET stats = ?, seen = ? WHERE account = ?")
    .bind(JSON.stringify(stats), Date.now(), account)
    .run();
  return json({ ok: true });
}

async function postActivity(request: Request, env: Env, account: string): Promise<Response> {
  const body = await readJson(request, 64 * 1024);
  await allow(env, `activity:${account}`, 60, 3600 * 1000);
  const items = Array.isArray(body.items) ? body.items.slice(0, 30) : [];
  const rows: unknown[][] = [];
  const seen = new Set<string>();
  for (const raw of items) {
    if (!raw || typeof raw !== "object") continue;
    const item = raw as Record<string, unknown>;
    const kind = typeof item.kind === "string" && ACTIVITY_KINDS.has(item.kind) ? item.kind : null;
    const metaId = clean(item.metaId, 64);
    const title = clean(item.title, 200);
    const at =
      typeof item.at === "number" && Number.isFinite(item.at) && item.at > 0 && item.at < 4e12
        ? Math.floor(item.at)
        : undefined;
    if (!kind || !metaId || !title || at === undefined) continue;
    const key = `${kind}:${metaId}`;
    if (seen.has(key)) continue;
    seen.add(key);
    const rating =
      typeof item.rating === "number" && item.rating >= 0 && item.rating <= 10 ? item.rating : null;
    rows.push([
      account,
      key,
      kind,
      metaId,
      title,
      safePoster(item.poster) ?? null,
      clean(item.subtitle, 60) || null,
      rating,
      at,
    ]);
  }
  await env.DB.batch([
    env.DB.prepare("DELETE FROM activity WHERE account = ?").bind(account),
    ...rows.map((r) =>
      env.DB.prepare(
        "INSERT INTO activity (account, key, kind, meta_id, title, poster, subtitle, rating, at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)",
      ).bind(...r),
    ),
    env.DB.prepare("UPDATE profiles SET seen = ? WHERE account = ?").bind(Date.now(), account),
  ]);
  return json({ ok: true, stored: rows.length });
}

/** Off until the person turns it on, as the switch in the apps says. */
const sharesActivity = (prefs: Prefs): boolean => prefs.shareActivity === true;

/** What a viewer may see of someone's lists: the owner always; others per the person's choices. */
async function canSee(
  env: Env,
  user: UserRow,
  viewer: string | null,
  kind: "activity" | "friends",
): Promise<boolean> {
  if (viewer === user.id) return true;
  const prefs = parse<Prefs>((await profileOf(env, user.id)).prefs);
  const friend = viewer ? (await edgeBetween(env, viewer, user.id))?.status === "friends" : false;
  if (prefs.private === true && !friend) return false;
  if (kind === "activity") return sharesActivity(prefs);
  const visibility = FRIEND_VISIBILITY.has(prefs.friendsVisibility ?? "")
    ? prefs.friendsVisibility
    : "everyone";
  return visibility === "everyone" || (visibility === "friends" && friend);
}

async function activityOf(
  env: Env,
  user: UserRow,
  viewer: string | null,
  limit: number,
): Promise<Response> {
  if (!(await canSee(env, user, viewer, "activity"))) return json([]);
  const { results } = await env.DB.prepare(
    "SELECT key, kind, meta_id, title, poster, subtitle, rating, at FROM activity WHERE account = ? ORDER BY at DESC LIMIT ?",
  )
    .bind(user.id, Math.min(Math.max(limit, 1), 30))
    .all<{
      key: string;
      kind: string;
      meta_id: string;
      title: string;
      poster: string | null;
      subtitle: string | null;
      rating: number | null;
      at: number;
    }>();
  return json(
    results.map((r) => ({
      id: r.key,
      kind: r.kind,
      title: r.title,
      posterUrl: r.poster ?? undefined,
      subtitle: r.subtitle ?? undefined,
      rating: r.rating ?? undefined,
      at: new Date(r.at).toISOString(),
      metaId: r.meta_id,
    })),
  );
}

type Card = {
  handle: string;
  alias: string;
  avatarUrl?: string;
  slogan?: string;
  online: boolean;
  presence: string;
  status: string;
  mutual?: boolean;
};

/**
 * What a card needs, read in one query for any number of people (a request may make 50 queries,
 * so nothing here runs per person). The picture is not read, only whether there is one.
 */
type CardRow = {
  id: string;
  username: string;
  username_key: string;
  alias: string | null;
  slogan: string | null;
  presence: string | null;
  seen: number | null;
  has_avatar: number | null;
  avatar_at: number | null;
  hidden: number;
};
const CARD_COLUMNS =
  "u.id, u.username, u.username_key, p.alias, p.slogan, p.presence, p.seen, p.avatar IS NOT NULL AS has_avatar, p.avatar_at, COALESCE(m.hidden, 0) AS hidden";
/** Joins a user's profile and moderation row; a profile that was never made counts as offline. */
const CARD_JOINS =
  "LEFT JOIN profiles p ON p.account = u.id LEFT JOIN moderation m ON m.account = u.id";
const NOT_HIDDEN = "COALESCE(m.hidden, 0) != 1";
const NOT_PRIVATE =
  "COALESCE(CASE WHEN json_valid(p.prefs) THEN json_extract(p.prefs, '$.private') END, 0) != 1";

function cardFrom(request: Request, row: CardRow): Card {
  const { presence, online } = presenceOf(
    { presence: row.presence ?? "online", seen: row.seen ?? 0 },
    Date.now(),
  );
  return {
    handle: row.username_key,
    alias: row.alias || row.username,
    avatarUrl: avatarUrl(
      request,
      row.username_key,
      row.has_avatar === 1,
      row.avatar_at ?? 0,
      row.hidden === 1,
    ),
    slogan: row.slogan || undefined,
    online,
    presence,
    status: presence,
  };
}

async function friendsOf(
  request: Request,
  env: Env,
  account: string,
  viewer: string | null,
): Promise<Card[]> {
  const { results } = await env.DB.prepare(
    `SELECT ${CARD_COLUMNS} FROM friends f JOIN users u ON u.id = CASE WHEN f.a = ?1 THEN f.b ELSE f.a END ${CARD_JOINS}
     WHERE f.status = 'friends' AND (f.a = ?1 OR f.b = ?1) AND ${NOT_HIDDEN} LIMIT 500`,
  )
    .bind(account)
    .all<CardRow>();
  const mine = viewer && viewer !== account ? new Set(await friendIds(env, viewer)) : null;
  return results.map((row) => {
    const card = cardFrom(request, row);
    return mine ? { ...card, mutual: mine.has(row.id) } : card;
  });
}

async function friendIds(env: Env, account: string): Promise<string[]> {
  const { results } = await env.DB.prepare(
    "SELECT a, b FROM friends WHERE status = 'friends' AND (a = ? OR b = ?)",
  )
    .bind(account, account)
    .all<{ a: string; b: string }>();
  return results.map((e) => (e.a === account ? e.b : e.a));
}

async function notify(
  env: Env,
  account: string,
  type: string,
  actor: string,
  entityId: string,
  title: string,
): Promise<void> {
  await env.DB.prepare(
    "INSERT INTO notifications (id, account, type, actor, entity_id, title, at) VALUES (?, ?, ?, ?, ?, ?, ?)",
  )
    .bind(randomToken(12), account, type, actor, entityId, title, Date.now())
    .run();
}

async function nameOf(env: Env, id: string): Promise<string> {
  const user = await userById(env, id);
  if (!user) return "Someone";
  return (await profileOf(env, id)).alias || user.username;
}

async function requestFriend(request: Request, env: Env, account: string): Promise<Response> {
  const body = await readJson(request);
  await allow(env, `friendreq:${account}`, 40, 24 * 3600 * 1000);
  const target = await userByHandle(env, clean(body.handle, 64));
  if (!target || (await isHidden(env, target.id)) || (await isHidden(env, account)))
    throw new HttpError(404, "not_found");
  if (target.id === account) throw new HttpError(400, "validation");
  const existing = await edgeBetween(env, account, target.id);
  if (existing) {
    if (existing.status === "pending" && existing.b === account) {
      await env.DB.prepare("UPDATE friends SET status = 'friends' WHERE id = ?")
        .bind(existing.id)
        .run();
      return json({ edge: { id: existing.id, status: "friends" } });
    }
    return json({ edge: { id: existing.id, status: existing.status } });
  }
  const id = randomToken(12);
  await env.DB.prepare("INSERT INTO friends (id, a, b, status, at) VALUES (?, ?, ?, 'pending', ?)")
    .bind(id, account, target.id, Date.now())
    .run();
  await notify(
    env,
    target.id,
    "friend-request",
    account,
    id,
    `${await nameOf(env, account)} sent you a friend request`,
  );
  return json({ edge: { id, status: "pending" } });
}

async function pendingList(request: Request, env: Env, account: string) {
  const { results } = await env.DB.prepare(
    `SELECT f.id AS edge_id, f.at AS edge_at, ${CARD_COLUMNS} FROM friends f JOIN users u ON u.id = f.a ${CARD_JOINS}
     WHERE f.b = ? AND f.status = 'pending' AND ${NOT_HIDDEN} ORDER BY f.at DESC LIMIT 100`,
  )
    .bind(account)
    .all<CardRow & { edge_id: string; edge_at: number }>();
  return results.map((row) => {
    const card = cardFrom(request, row);
    return {
      edgeId: row.edge_id,
      from: { handle: card.handle, alias: card.alias, avatarUrl: card.avatarUrl },
      slogan: card.slogan,
      createdAt: new Date(row.edge_at).toISOString(),
    };
  });
}

async function answerFriend(
  env: Env,
  account: string,
  edgeId: string,
  accept: boolean,
): Promise<Response> {
  const edge = await env.DB.prepare("SELECT id, a, b, status FROM friends WHERE id = ?")
    .bind(edgeId)
    .first<Edge>();
  if (!edge || edge.b !== account || edge.status !== "pending")
    throw new HttpError(404, "not_found");
  // A hidden account's request stays as it is (it returns if the account is unhidden), and a hidden
  // account cannot answer with a notification to the person who asked.
  if (accept && ((await isHidden(env, edge.a)) || (await isHidden(env, account))))
    throw new HttpError(404, "not_found");
  await env.DB.prepare("DELETE FROM notifications WHERE account = ? AND entity_id = ?")
    .bind(account, edgeId)
    .run();
  if (!accept) {
    await env.DB.prepare("DELETE FROM friends WHERE id = ?").bind(edgeId).run();
    return json({ ok: true });
  }
  await env.DB.prepare("UPDATE friends SET status = 'friends' WHERE id = ?").bind(edgeId).run();
  await notify(
    env,
    edge.a,
    "friend-accepted",
    account,
    edgeId,
    `${await nameOf(env, account)} accepted your friend request`,
  );
  return json({ edge: { id: edgeId, status: "friends" } });
}

async function removeFriend(request: Request, env: Env, account: string): Promise<Response> {
  const body = await readJson(request);
  const target = await visibleUser(env, clean(body.handle, 64), account);
  const edge = await edgeBetween(env, account, target.id);
  if (edge) {
    await env.DB.prepare("DELETE FROM friends WHERE id = ?").bind(edge.id).run();
    await env.DB.prepare("DELETE FROM notifications WHERE entity_id = ?").bind(edge.id).run();
  }
  return json({ ok: true });
}

async function searchUsers(request: Request, env: Env, account: string): Promise<Response> {
  await allow(env, `search:${account}`, 120, 3600 * 1000);
  const q =
    new URL(request.url).searchParams.get("q")?.replace(/^@/, "").trim().toLowerCase() ?? "";
  if (q.length < 2 || q.length > 32) return json({ users: [] });
  const like = `${q.replace(/[\\%_]/g, "\\$&")}%`;
  // Same rule as canSee/summary: a private profile is found by its owner and its friends only, and
  // a hidden account only by itself. Decided in the query so that rows left out do not use up the 8.
  const { results } = await env.DB.prepare(
    `SELECT ${CARD_COLUMNS} FROM users u ${CARD_JOINS}
     WHERE u.username_key LIKE ?1 ESCAPE '\\'
       AND (u.id = ?2 OR (${NOT_HIDDEN}
         AND (${NOT_PRIVATE} OR EXISTS (
           SELECT 1 FROM friends f WHERE f.status = 'friends'
             AND ((f.a = u.id AND f.b = ?2) OR (f.b = u.id AND f.a = ?2))))))
     ORDER BY u.username_key LIMIT 8`,
  )
    .bind(like, account)
    .all<CardRow>();
  const users = [];
  for (const row of results) {
    const card = cardFrom(request, row);
    users.push({
      handle: card.handle,
      alias: card.alias,
      avatarUrl: card.avatarUrl,
      verified: false,
      online: card.online,
    });
  }
  return json({ users });
}

const REPORT_REASONS = new Set([
  "offensive-name",
  "offensive-content",
  "impersonation",
  "harassment",
  "spam",
  "other",
]);

/** A person reports a profile; the report waits for the operator (see admin.ts). */
async function reportProfile(request: Request, env: Env, account: string): Promise<Response> {
  const body = await readJson(request, 4 * 1024);
  await allow(env, `report:${account}`, 10, 24 * 3600 * 1000);
  const target = await visibleUser(env, clean(body.handle, 64), account);
  if (target.id === account) throw new HttpError(400, "validation");
  const reason =
    typeof body.reason === "string" && REPORT_REASONS.has(body.reason) ? body.reason : "other";
  const key = `${account}>${target.id}`;
  const open = await env.DB.prepare(
    "SELECT 1 AS x FROM reports WHERE kind = 'profile' AND json_extract(body, '$.key') = ? AND json_extract(body, '$.status') = 'open'",
  )
    .bind(key)
    .first();
  if (open) return json({ ok: true, duplicate: true });
  const profile = await profileOf(env, target.id);
  await env.DB.prepare("INSERT INTO reports (kind, at, body) VALUES ('profile', ?, ?)")
    .bind(
      new Date().toISOString(),
      JSON.stringify({
        key,
        status: "open",
        reporter: account,
        handle: target.username_key,
        reason,
        details: clean(body.details, 500),
        // What the page said when it was reported, in case it changes afterwards.
        snapshot: {
          username: target.username,
          alias: profile.alias,
          slogan: profile.slogan,
          description: profile.description,
        },
      }),
    )
    .run();
  return json({ ok: true }, 201);
}

const SHARE_TYPES = new Set(["movie", "series"]);
const MAX_SHARE_ITEMS = 100;
const MAX_SHARE_BYTES = 64 * 1024;

/** The parts of a collection that travel to a friend; everything is text with fixed limits. */
async function shareBody(
  env: Env,
  raw: unknown,
): Promise<{ name: string; body: string; count: number }> {
  const c = (raw ?? {}) as Record<string, unknown>;
  const name = clean(c.name, 80);
  const description = clean(c.description, 500);
  if (!name || !Array.isArray(c.items) || c.items.length > MAX_SHARE_ITEMS)
    throw new HttpError(422, "validation");
  await checkText(env, name, description);
  const items: Record<string, unknown>[] = [];
  for (const entry of c.items) {
    const it = (entry ?? {}) as Record<string, unknown>;
    const id = clean(it.id, 128);
    const type = typeof it.type === "string" ? it.type : "";
    const title = clean(it.name, 120);
    if (!id || !title || !SHARE_TYPES.has(type)) continue;
    const item: Record<string, unknown> = { id, type, name: title };
    const alt = clean(it.altTitle, 120);
    if (alt) item.altTitle = alt;
    const poster = safePoster(it.poster);
    if (poster) item.poster = poster;
    items.push(item);
  }
  if (!items.length) throw new HttpError(422, "validation");
  const body = JSON.stringify({
    name,
    description: description || undefined,
    numbered: c.numbered === true,
    items,
  });
  if (body.length > MAX_SHARE_BYTES) throw new HttpError(413, "too_large");
  return { name, body, count: items.length };
}

async function sendCollection(request: Request, env: Env, account: string): Promise<Response> {
  const body = await readJson(request);
  await allow(env, `share:${account}`, 30, 24 * 3600 * 1000);
  const target = await userByHandle(env, clean(body.handle, 64));
  if (
    !target ||
    target.id === account ||
    (await isHidden(env, target.id)) ||
    (await isHidden(env, account))
  )
    throw new HttpError(404, "not_found");
  const edge = await edgeBetween(env, account, target.id);
  if (edge?.status !== "friends") throw new HttpError(403, "not_friends");
  await allow(env, `share:${account}:${target.id}`, 10, 24 * 3600 * 1000);
  const source = clean((body.collection as Record<string, unknown> | undefined)?.id, 128);
  if (!source) throw new HttpError(422, "validation");
  const copy = await shareBody(env, body.collection);
  const id = randomToken(12);
  await env.DB.prepare(
    "INSERT INTO shares (id, sender, recipient, source_id, body, at) VALUES (?, ?, ?, ?, ?, ?)",
  )
    .bind(id, account, target.id, source, copy.body, Date.now())
    .run();
  await notify(
    env,
    target.id,
    "collection-share",
    account,
    id,
    `${await nameOf(env, account)} sent you a collection: ${copy.name}`,
  );
  return json({ id }, 201);
}

async function readShare(
  request: Request,
  env: Env,
  account: string,
  id: string,
): Promise<Response> {
  const row = await env.DB.prepare(
    "SELECT id, sender, source_id, body, at FROM shares WHERE id = ? AND recipient = ?",
  )
    .bind(id, account)
    .first<{ id: string; sender: string; source_id: string; body: string; at: number }>();
  const from = row ? await userById(env, row.sender) : null;
  if (!row || !from || (await isHidden(env, row.sender))) throw new HttpError(404, "not_found");
  return json({
    id: row.id,
    from: {
      handle: from.username_key,
      alias: (await profileOf(env, from.id)).alias || from.username,
    },
    collection: { ...parse<Record<string, unknown>>(row.body), id: row.source_id },
    sentAt: new Date(row.at).toISOString(),
  });
}

/** The receiver is done with it, whether they saved a copy or not. */
async function discardShare(env: Env, account: string, id: string): Promise<Response> {
  await env.DB.batch([
    env.DB.prepare("DELETE FROM shares WHERE id = ? AND recipient = ?").bind(id, account),
    env.DB.prepare("DELETE FROM notifications WHERE account = ? AND entity_id = ?").bind(
      account,
      id,
    ),
  ]);
  return json({ ok: true });
}

/**
 * The text of a notice that names a person is built here, from that person's name now, so a
 * rename or a changed alias shows at once and the old name is never kept. The wording is the one
 * `requestFriend`, `answerFriend` and `sendCollection` used to store. A notice without a person
 * (the operator's) and one whose row it needs is gone keep the text stored with them.
 */
function noticeTitle(n: {
  type: string;
  title: string;
  username: string | null;
  alias: string | null;
  share_name: string | null;
}): string {
  if (n.username === null) return n.title;
  const name = n.alias || n.username;
  if (n.type === "friend-request") return `${name} sent you a friend request`;
  if (n.type === "friend-accepted") return `${name} accepted your friend request`;
  if (n.type === "collection-share" && n.share_name !== null)
    return `${name} sent you a collection: ${n.share_name}`;
  return n.title;
}

async function notificationsOf(env: Env, account: string) {
  const { results } = await env.DB.prepare(
    `SELECT n.id, n.type, n.actor, n.entity_id, n.title, n.at, n.read, u.username, p.alias,
       CASE WHEN json_valid(s.body) THEN json_extract(s.body, '$.name') END AS share_name
     FROM notifications n
     LEFT JOIN moderation m ON m.account = n.actor
     LEFT JOIN users u ON u.id = n.actor
     LEFT JOIN profiles p ON p.account = n.actor
     LEFT JOIN shares s ON n.type = 'collection-share' AND s.id = n.entity_id AND s.recipient = n.account
     WHERE n.account = ? AND ${NOT_HIDDEN} ORDER BY n.at DESC LIMIT 50`,
  )
    .bind(account)
    .all<{
      id: string;
      type: string;
      actor: string | null;
      entity_id: string | null;
      title: string;
      at: number;
      read: number;
      username: string | null;
      alias: string | null;
      share_name: string | null;
    }>();
  return {
    notifications: results.map((n) => ({
      id: n.id,
      type: n.type,
      read: n.read === 1,
      createdAt: new Date(n.at).toISOString(),
      actorId: n.actor ?? undefined,
      entityType: n.type === "friend-request" ? "friendEdge" : undefined,
      entityId: n.entity_id ?? undefined,
      title: noticeTitle(n),
    })),
    unread: results.filter((n) => n.read === 0).length,
  };
}

function imageType(bytes: Uint8Array): string | null {
  const ascii = (from: number, to: number) => String.fromCharCode(...bytes.slice(from, to));
  if (bytes.length > 12 && ascii(0, 4) === "RIFF" && ascii(8, 12) === "WEBP") return "image/webp";
  if (bytes.length > 8 && bytes[0] === 0x89 && ascii(1, 4) === "PNG") return "image/png";
  if (bytes.length > 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff)
    return "image/jpeg";
  return null;
}

async function uploadAvatar(request: Request, env: Env, account: string): Promise<Response> {
  await allow(env, `avatar:${account}`, 30, 24 * 3600 * 1000);
  const form = await request.formData().catch(() => null);
  const file = form?.get("avatar");
  if (!file || typeof file === "string") throw new HttpError(400, "validation");
  const bytes = new Uint8Array(await (file as File).arrayBuffer());
  if (bytes.length === 0 || bytes.length > MAX_AVATAR) throw new HttpError(413, "too_large");
  if (!imageType(bytes)) throw new HttpError(400, "validation");
  await profileOf(env, account);
  await env.DB.prepare("UPDATE profiles SET avatar = ?, avatar_at = ?, seen = ? WHERE account = ?")
    .bind(b64url(bytes), Date.now(), Date.now(), account)
    .run();
  const user = (await userById(env, account)) as UserRow;
  return json(await summary(request, env, user, account));
}

async function removeAvatar(request: Request, env: Env, account: string): Promise<Response> {
  await profileOf(env, account);
  await env.DB.prepare("UPDATE profiles SET avatar = NULL, avatar_at = 0 WHERE account = ?")
    .bind(account)
    .run();
  const user = (await userById(env, account)) as UserRow;
  return json(await summary(request, env, user, account));
}

async function serveAvatar(env: Env, handle: string): Promise<Response> {
  const user = await userByHandle(env, handle);
  const row = user
    ? await env.DB.prepare(
        `SELECT p.avatar FROM profiles p LEFT JOIN moderation m ON m.account = p.account
         WHERE p.account = ? AND ${NOT_HIDDEN}`,
      )
        .bind(user.id)
        .first<{ avatar: string | null }>()
    : null;
  if (!row?.avatar) return json({ error: "not_found" }, 404);
  const bytes = fromB64url(row.avatar);
  const type = imageType(bytes);
  if (!type) return json({ error: "not_found" }, 404);
  return new Response(bytes, {
    headers: {
      "Content-Type": type,
      // Kept by the device alone: a hidden or deleted picture must be gone from Cloudflare at once.
      "Cache-Control": "private, max-age=86400",
      "X-Content-Type-Options": "nosniff",
      "Content-Security-Policy": "default-src 'none'; sandbox",
      "Access-Control-Allow-Origin": "*",
      "Cross-Origin-Resource-Policy": "cross-origin",
    },
  });
}

/** Routes under /social. Returns null for a path that is not one of them. */
export async function social(request: Request, env: Env, path: string): Promise<Response | null> {
  if (!path.startsWith("/social/")) return null;
  const method = request.method;
  const rest = path.slice("/social/".length).split("/");
  const url = new URL(request.url);

  if (method === "GET" && rest[0] === "avatar" && rest[1]) return serveAvatar(env, rest[1]);

  if (rest[0] === "u" && rest[1] && rest[1] !== "me" && method === "GET") {
    const viewer = await optionalAccount(request, env);
    const user = await userByHandle(env, rest[1]);
    if (!user || (viewer !== user.id && (await isHidden(env, user.id))))
      throw new HttpError(404, "not_found");
    if (!rest[2]) return json(await summary(request, env, user, viewer));
    if (rest[2] === "activity")
      return activityOf(env, user, viewer, Number(url.searchParams.get("limit")) || 24);
    if (rest[2] === "friends")
      return json(
        (await canSee(env, user, viewer, "friends"))
          ? await friendsOf(request, env, user.id, viewer)
          : [],
      );
    if (rest[2] === "badges") return json([]);
    if (rest[2] === "comments") return json({ total: 0, comments: [] });
    return null;
  }

  const account = await accountOf(request, env);
  if (method === "PATCH" && path === "/social/me/profile")
    return patchProfile(request, env, account);
  if (method === "POST" && path === "/social/u/me/stats") return postStats(request, env, account);
  if (method === "POST" && path === "/social/activity") return postActivity(request, env, account);
  if (method === "POST" && path === "/social/profile/avatar")
    return uploadAvatar(request, env, account);
  if (method === "POST" && path === "/social/profile/avatar/remove")
    return removeAvatar(request, env, account);
  if (method === "GET" && path === "/social/friends") {
    await touch(env, account);
    return json({ friends: await friendsOf(request, env, account, null) });
  }
  if (method === "GET" && path === "/social/friends/pending")
    return json({ pending: await pendingList(request, env, account) });
  if (method === "POST" && path === "/social/friends/request")
    return requestFriend(request, env, account);
  if (method === "POST" && path === "/social/friends/remove")
    return removeFriend(request, env, account);
  if (
    method === "POST" &&
    rest[0] === "friends" &&
    rest[1] &&
    (rest[2] === "accept" || rest[2] === "decline")
  ) {
    return answerFriend(env, account, decodeURIComponent(rest[1]), rest[2] === "accept");
  }
  if (method === "POST" && path === "/social/collections/send")
    return sendCollection(request, env, account);
  if (rest[0] === "collections" && rest[1] === "share" && rest[2]) {
    const id = decodeURIComponent(rest[2]);
    if (method === "GET" && !rest[3]) return readShare(request, env, account, id);
    if (method === "POST" && rest[3] === "discard") return discardShare(env, account, id);
  }
  if (method === "POST" && path === "/social/report") return reportProfile(request, env, account);
  if (method === "GET" && path === "/social/users/search")
    return searchUsers(request, env, account);
  if (method === "GET" && path === "/social/me/notifications")
    return json(await notificationsOf(env, account));
  // What the apps' poll used to ask for in two calls. Only a poll sent with ?active=1, by a
  // window that is in use, keeps the account showing as online; a hidden app polls without it.
  if (method === "GET" && path === "/social/me/poll") {
    if (new URL(request.url).searchParams.get("active") === "1") await touch(env, account);
    const [notes, pending] = await Promise.all([
      notificationsOf(env, account),
      pendingList(request, env, account),
    ]);
    return json({ ...notes, pending });
  }
  if (method === "POST" && path === "/social/me/notifications/read") {
    await env.DB.prepare("UPDATE notifications SET read = 1 WHERE account = ?").bind(account).run();
    return json({ ok: true });
  }
  return null;
}
