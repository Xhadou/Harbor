// Protocol tests for the Harbor service. Local only: never point BASE at the production URL.
//
// Run against `npx wrangler dev --port 8788 --var TOKEN_KEY:local-test-key` after
// `npx wrangler d1 execute harbor-service --local --file schema.sql` (see README.md).
// Use a fresh local database each time: sign-ups are limited to 10 an hour per address.
//
// Optional switches (the checks behind them print SKIP, or are not run, when a switch is off):
//   BASE_NO_KEY=http://127.0.0.1:8789   a second local server on the same database started
//       WITHOUT `--var TOKEN_KEY`: checks sign-up, refresh, logout, /me and sync answer 500
//       `server_misconfigured` there and leave no account or session behind.
//   LOCAL_DB_DIR=<the --persist-to directory>   seeds 40 friends and 40 requests directly, and
//       lets the hidden-account checks work without ADMIN_KEY. The checks that names in
//       notifications follow a rename need it too (they use the real admin routes with ADMIN_KEY).
//   ADMIN_KEY=<the server's --var ADMIN_KEY:...>   runs the moderation and ranking checks.
//   Start the server with `--var COUNT_QUERIES:1` (the exact value 1) to also check query budgets.
import { execFileSync } from "node:child_process";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
const B = process.env.BASE ?? "http://127.0.0.1:8788";
let failed = 0;
const ok = (name, cond, got) => {
  if (!cond) failed += 1;
  console.log(cond ? "PASS" : "FAIL", name, cond ? "" : JSON.stringify(got));
};
// Set when the server runs with `--var COUNT_QUERIES:1`: how many D1 queries the last answer cost.
let queries = null;
const call = async (path, body, token, method) => {
  const r = await fetch(B + path, {
    method: method ?? (body ? "POST" : "GET"),
    headers: {
      "Content-Type": "application/json",
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: body && JSON.stringify(body),
  });
  queries = r.headers.has("x-harbor-queries") ? Number(r.headers.get("x-harbor-queries")) : null;
  return [r.status, await r.json().catch(() => null)];
};
// LOCAL_DB_DIR is the `--persist-to` directory of the local server under test. It lets the suite
// write rows the API cannot (many friends at once, a stale `seen`); never set it for a deployment.
const DB_DIR = process.env.LOCAL_DB_DIR;
const sql = (text) => {
  const file = join(mkdtempSync(join(tmpdir(), "harbor-seed-")), "seed.sql");
  writeFileSync(file, text);
  try {
    execFileSync(
      "npx",
      [
        "wrangler",
        "d1",
        "execute",
        "harbor-service",
        "--local",
        "--persist-to",
        DB_DIR,
        "--file",
        file,
      ],
      { cwd: new URL("..", import.meta.url).pathname, stdio: "pipe" },
    );
  } catch (e) {
    console.error(String(e.stdout), String(e.stderr));
    throw e;
  }
};
const rowsOf = (query) =>
  JSON.parse(
    execFileSync(
      "npx",
      [
        "wrangler",
        "d1",
        "execute",
        "harbor-service",
        "--local",
        "--persist-to",
        DB_DIR,
        "--json",
        "--command",
        query,
      ],
      { cwd: new URL("..", import.meta.url).pathname, stdio: "pipe" },
    ).toString(),
  )[0].results;
const name = `tester${Date.now() % 1e6}`;
if (process.env.BASE_NO_KEY) {
  const noKey = process.env.BASE_NO_KEY;
  const at = async (path, body, token) => {
    const r = await fetch(`${noKey}/themes/api${path}`, {
      method: body ? "POST" : "GET",
      headers: {
        "Content-Type": "application/json",
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
      },
      body: body && JSON.stringify(body),
    });
    return [r.status, await r.json().catch(() => null)];
  };
  const early = `nokey${Date.now() % 1e6}`;
  let [ns, nd] = await at("/identity/api/register", { username: early, password: "longenough1" });
  ok("sign-up without a signing key says so", ns === 500 && nd?.error === "server_misconfigured", [
    ns,
    nd,
  ]);
  const [rs, rd] = await call("/themes/api/identity/api/register", {
    username: early,
    password: "longenough1",
  });
  ok("and leaves no half-made account behind", rs === 201, rd);
  // The same database, so this account and its session are real; only the server lacks the key.
  [ns, nd] = await at("/identity/api/login", { username: early, password: "longenough1" });
  ok("sign-in without a signing key says so", ns === 500 && nd?.error === "server_misconfigured", [
    ns,
    nd,
  ]);
  [ns, nd] = await at("/identity/api/token/refresh", { refresh: rd.refresh });
  ok("renewal without a signing key says so", ns === 500 && nd?.error === "server_misconfigured", [
    ns,
    nd,
  ]);
  const [ks, kd] = await call("/themes/api/identity/api/token/refresh", { refresh: rd.refresh });
  ok("and the session it asked about is untouched", ks === 200 && kd.token, [ks, kd]);
  [ns, nd] = await at("/identity/api/me", null, rd.token);
  ok(
    "a lookup is not mistaken for signed out",
    ns === 500 && nd?.error === "server_misconfigured",
    [ns, nd],
  );
  [ns, nd] = await at("/auth/logout", {}, rd.token);
  ok("logout does not say ok", ns === 500 && nd?.error === "server_misconfigured", [ns, nd]);
  [ns, nd] = await at("/sync/v1/state", null, rd.token);
  ok("sync does not say signed out", ns === 500 && nd?.error === "server_misconfigured", [ns, nd]);
  [ns, nd] = await call("/themes/api/identity/api/me", null, rd.token);
  ok("logout without a key ended nothing", ns === 200, [ns, nd]);
}
{
  const r = await fetch(`${B}/themes/api/social/me/profile`, {
    method: "OPTIONS",
    headers: { Origin: "https://example.test", "Access-Control-Request-Method": "PATCH" },
  });
  const methods = (r.headers.get("access-control-allow-methods") ?? "").split(/\s*,\s*/);
  ok(
    "the preflight allows PATCH, PUT and DELETE",
    r.status === 204 && ["GET", "POST", "PATCH", "PUT", "DELETE"].every((m) => methods.includes(m)),
    [r.status, methods],
  );
}
let [s, d] = await call("/themes/api/identity/api/register", {
  username: "ab",
  password: "longenough1",
});
ok("short name refused", s === 422 && d.message === "too-short", d);
[s, d] = await call("/themes/api/identity/api/register", { username: name, password: "short" });
ok("short password refused", s === 422 && d.message === "password_too_short", d);
[s, d] = await call("/themes/api/identity/api/register", {
  username: name,
  password: "longenough1",
});
ok("register", s === 201 && d.token && d.refresh && d.user.username === name && d.recoveryCode, d);
const first = d;
[s, d] = await call("/themes/api/identity/api/register", {
  username: name.toUpperCase(),
  password: "longenough1",
});
ok("name taken, any case", s === 409 && d.error === "username_taken", d);
[s, d] = await call("/themes/api/identity/api/me", null, first.token);
ok("me", s === 200 && d.user.id === first.user.id, d);
[s, d] = await call("/themes/api/identity/api/me", null, first.token + "x");
ok("forged token refused", s === 401, d);
[s, d] = await call("/themes/api/identity/api/login", {
  username: name,
  password: "wrong-password",
});
ok("wrong password", s === 401 && d.error === "bad_credentials", d);
[s, d] = await call("/themes/api/identity/api/login", {
  username: name.toLowerCase(),
  password: "longenough1",
});
ok("login", s === 200 && d.user.id === first.user.id, d);
const second = d;
[s, d] = await call("/themes/api/identity/api/token/refresh", { refresh: second.refresh });
ok("refresh rotates", s === 200 && d.refresh !== second.refresh && d.token, d);
const rotated = d;
[s, d] = await call("/themes/api/identity/api/token/refresh", { refresh: second.refresh });
ok("the replaced credential still works while its successor is unused", s === 200, d);
[s, d] = await call("/themes/api/identity/api/token/refresh", { refresh: "nope.nope" });
ok("unknown refresh", s === 401 && d.error === "refresh_invalid", d);
{
  const renew = (refresh) => call("/themes/api/identity/api/token/refresh", { refresh });
  const signIn = async () =>
    (await call("/themes/api/identity/api/login", { username: name, password: "longenough1" }))[1];
  const start = await signIn();
  const r1 = await renew(start.refresh);
  const r2 = await renew(r1[1].refresh);
  ok(
    "renewal, twice in a row",
    r1[0] === 200 && r2[0] === 200 && r2[1].refresh !== r1[1].refresh && r2[1].token,
    r2,
  );
  // The answer to this renewal is lost: the device still holds r2 and tries again with it.
  await renew(r2[1].refresh);
  const retry = await renew(r2[1].refresh);
  ok(
    "a retry after a lost answer gets a new credential",
    retry[0] === 200 && retry[1].refresh !== r2[1].refresh,
    retry,
  );
  const later = await renew(retry[1].refresh);
  ok(
    "the credential from the retry renews later",
    later[0] === 200 && later[1].refresh !== retry[1].refresh && later[1].refresh !== r2[1].refresh,
    later,
  );
  const again = await renew(later[1].refresh);
  ok("and keeps renewing", again[0] === 200, again);
  // A credential two renewals old is neither current nor previous: the session ends.
  const other = await signIn();
  const o1 = await renew(other.refresh);
  const o2 = await renew(o1[1].refresh);
  const stale = await renew(other.refresh);
  ok(
    "a stale credential is refused",
    o2[0] === 200 && stale[0] === 401 && stale[1].error === "refresh_invalid",
    stale,
  );
  const after = await renew(o2[1].refresh);
  ok("and the session it belonged to is ended", after[0] === 401, after);
  if (DB_DIR) {
    // The answer to a renewal is lost and the device only tries again much later: a laptop
    // that sent it during a few seconds awake, or a TV that lost the network.
    const slept = await signIn();
    await renew(slept.refresh);
    sql("UPDATE sessions SET prev_until = 1;");
    const woke = await renew(slept.refresh);
    ok("a lost answer retried much later still renews", woke[0] === 200 && woke[1].refresh, woke);
    const next = await renew(woke[1].refresh);
    ok("and the credential it got then works", next[0] === 200, next);
    const old = await renew(slept.refresh);
    ok("once a newer one was used, the old one ends the session", old[0] === 401, old);
  }
  // Renewals of one credential that overlap: the stored credential changes under all but the
  // first writer, which answers 409 refresh_conflict (a later reader may instead use the
  // credential just replaced, which still works while its successor is unused). Overlap is a race, so it
  // is tried on a few fresh sessions until a conflict shows up.
  let raced = null;
  for (let round = 0; round < 6 && !raced; round += 1) {
    const racer = await signIn();
    const answers = await Promise.all(Array.from({ length: 10 }, () => renew(racer.refresh)));
    if (answers.some(([status]) => status === 409)) raced = { racer, answers };
  }
  const conflicts = raced?.answers.filter(([status]) => status === 409) ?? [];
  ok(
    "overlapping renewals: one wins, the others get refresh_conflict",
    !!raced &&
      raced.answers.some(([status]) => status === 200) &&
      conflicts.every(([, body]) => body?.error === "refresh_conflict") &&
      raced.answers.every(([status]) => status === 200 || status === 409),
    raced?.answers.map(([status, body]) => [status, body?.error]) ?? "no overlap in 6 rounds",
  );
  if (raced) {
    // The conflict is not a stale credential: it must not end the session.
    const survivor = await renew(raced.racer.refresh);
    ok("a conflict leaves the session usable", survivor[0] === 200 && survivor[1].token, survivor);
  }
}
[s, d] = await call("/sync/v1/state", null, rotated.token);
ok("empty state", s === 200 && d.docs.length === 0, d);
[s, d] = await call(
  "/themes/api/sync/v1/push",
  {
    writes: [
      { key: "account:profiles", baseRev: 0, value: { list: [] } },
      { key: "p1:settings", baseRev: 0, value: { a: 1 } },
    ],
  },
  rotated.token,
);
ok("create two", s === 200 && d.results.every((r) => r.ok && r.rev > 1), d);
[s, d] = await call(
  "/sync/v1/push",
  { writes: [{ key: "p1:settings", baseRev: 0, value: { a: 2 } }] },
  rotated.token,
);
ok("stale write conflicts", d.results[0].ok === false && d.results[0].current.value.a === 1, d);
[s, d] = await call(
  "/sync/v1/push",
  { writes: [{ key: "p1:nonsense", baseRev: 0, value: {} }] },
  rotated.token,
);
ok("unknown section refused", s === 422, d);
[s, d] = await call(
  "/sync/v1/push",
  { writes: [{ key: "account:settings", baseRev: 0, value: {} }] },
  rotated.token,
);
ok("profile section under account refused", s === 422, d);
[s, d] = await call(
  "/sync/v1/push",
  { writes: [{ key: "p1:detail", baseRev: 0, value: { v: 1 } }] },
  rotated.token,
);
ok("detail created", d.results[0].ok && d.results[0].rev > 1, d);
const detail = d.results[0].rev;
[s, d] = await call(
  "/sync/v1/push",
  { writes: [{ key: "p1:detail", baseRev: detail, clear: true }] },
  rotated.token,
);
ok("detail cleared", d.results[0].ok && d.results[0].rev === 0, d);
[s, d] = await call(
  "/sync/v1/push",
  { writes: [{ key: "p1:detail", baseRev: detail, value: { v: 2 } }] },
  rotated.token,
);
ok(
  "a cleared document is not recreated from an old revision",
  s === 200 &&
    d.results[0].ok === false &&
    d.results[0].current.key === "p1:detail" &&
    d.results[0].current.rev === 0 &&
    d.results[0].current.value === null,
  d,
);
[s, d] = await call(
  "/sync/v1/push",
  { writes: [{ key: "p1:detail", baseRev: 0, value: { v: 3 } }] },
  rotated.token,
);
ok(
  "a cleared document is recreated from revision 0, past where it was",
  d.results[0].ok && d.results[0].rev > detail,
  d,
);
[s, d] = await call("/sync/v1/state", null, rotated.token);
const known = d.changes;
[s, d] = await call(`/sync/v1/state?since=${known}`, null, rotated.token);
ok("nothing new since", s === 200 && d.unchanged === true && d.docs === undefined, d);
// Manga is no longer synced; older apps that still send it must not lose the rest of the push.
[s, d] = await call(
  "/sync/v1/push",
  {
    writes: [
      { key: "p1:manga", baseRev: 0, value: { m: 1 } },
      { key: "p1:home", baseRev: 0, value: { h: 1 } },
    ],
  },
  rotated.token,
);
ok(
  "a retired section is skipped, the rest is kept",
  s === 200 &&
    d.results.length === 2 &&
    d.results.every((r) => r.ok) &&
    d.results.find((r) => r.key === "p1:home")?.rev > 1,
  d,
);
[s, d] = await call(`/sync/v1/state?since=${known}`, null, rotated.token);
ok(
  "a retired section is not stored",
  s === 200 &&
    d.changes > known &&
    d.docs.some((x) => x.key === "p1:home") &&
    !d.docs.some((x) => x.key === "p1:manga"),
  d,
);
[s, d] = await call("/sync/v1/state", null);
ok("state needs sign-in", s === 401, d);
// Apps send a value made from the password on the device; accounts made before still work.
{
  const login = "/themes/api/identity/api/login";
  const register = "/themes/api/identity/api/register";
  const key = "A".repeat(43);
  const fresh = `k${Date.now().toString(36)}`;
  let [ks, kd] = await call(register, { username: fresh, authKey: key });
  ok("register without a password", ks === 201 && kd.token, kd);
  [ks, kd] = await call(register, { username: `${fresh}x`, authKey: "short" });
  ok("malformed sign-in key refused", ks === 422, kd);
  [ks, kd] = await call(login, { username: fresh, authKey: key });
  ok("sign in without a password", ks === 200 && kd.token, kd);
  [ks, kd] = await call(login, { username: fresh, authKey: "B".repeat(43) });
  ok("wrong sign-in key", ks === 401 && kd.error === "bad_credentials", kd);
  [ks, kd] = await call(login, { username: fresh, password: "longenough1" });
  ok("an older app is told to update", ks === 409 && kd.error === "update_required", kd);

  const older = `o${Date.now().toString(36)}`;
  await call(register, { username: older, password: "longenough1" });
  [ks, kd] = await call(login, { username: older, authKey: key });
  ok("older account asks for the password once", ks === 409 && kd.error === "password_upgrade", kd);
  [ks, kd] = await call(login, { username: older, password: "wrong-password", authKey: key });
  ok("upgrade needs the right password", ks === 401, kd);
  [ks, kd] = await call(login, { username: older, password: "longenough1", authKey: key });
  ok("upgrade", ks === 200 && kd.token, kd);
  [ks, kd] = await call(login, { username: older, authKey: key });
  ok("upgraded account signs in without the password", ks === 200, kd);
  [ks, kd] = await call(login, { username: older, password: "longenough1" });
  ok("upgraded account no longer takes the password", ks === 409, kd);
}

[s, d] = await call("/themes/api/identity/api/recover", {
  username: name,
  recoveryCode: "AAAAA-AAAAA-AAAAA-AAAAA",
  password: "another-pass1",
});
ok("wrong recovery code", s === 401 && d.error === "recovery_invalid", d);
[s, d] = await call("/themes/api/identity/api/recover", {
  username: name,
  recoveryCode: first.recoveryCode.toLowerCase(),
  password: "another-pass1",
});
ok(
  "recover sets a new password and code",
  s === 200 && d.recoveryCode && d.recoveryCode !== first.recoveryCode,
  d,
);
const recovered = d;
{
  const device = (refresh, token) => call("/identity/api/session", { refresh }, token);
  const mine = recovered;
  [s, d] = await device(mine.refresh, mine.token);
  ok(
    "a signed-in device gets a session for another one",
    s === 201 && d.token && d.refresh && d.refresh !== mine.refresh && d.user.id === first.user.id,
    d,
  );
  const other = d;
  [s, d] = await call("/identity/api/me", null, other.token);
  ok("it is signed in to the same account", s === 200 && d.user.id === first.user.id, d);
  [s, d] = await device(mine.refresh, null);
  ok("not without an access token", s === 401 && d.error === "auth_required", d);
  [s, d] = await device("", mine.token);
  ok("nor with the access token alone", s === 401 && d.error === "refresh_invalid", d);
  [s, d] = await device(`${mine.refresh}x`, mine.token);
  ok("nor with a wrong refresh secret", s === 401 && d.error === "refresh_invalid", d);
  [s, d] = await call("/identity/api/token/refresh", { refresh: other.refresh });
  ok("the new session renews by itself", s === 200, d);
  const renewed = d;
  [s, d] = await device(other.refresh, renewed.token);
  ok("the secret just replaced still counts", s === 201, d);
  [s, d] = await call("/auth/logout", {}, renewed.token);
  [s, d] = await call("/identity/api/token/refresh", { refresh: renewed.refresh });
  ok("signing the new one out ends it", s === 401, d);
  [s, d] = await device(mine.refresh, mine.token);
  ok("and leaves the one that made it", s === 201, d);
  let last;
  for (let i = 0; i < 8; i += 1) last = await device(mine.refresh, mine.token);
  ok("ten an hour for an account", last[0] === 429 && last[1].error === "rate_limited", last);
}
[s, d] = await call("/themes/api/identity/api/token/refresh", { refresh: rotated.refresh });
ok("recovery signs the other devices out", s === 401 && d.error === "refresh_invalid", d);
[s, d] = await call("/themes/api/identity/api/login", {
  username: name,
  password: "another-pass1",
});
ok("login with the new password", s === 200, d);
[s, d] = await call(
  "/auth/change-password",
  { oldPassword: "another-pass1", newPassword: "third-pass-12" },
  recovered.token,
);
ok("change password", s === 200, d);
[s, d] = await call("/themes/api/identity/api/login", {
  username: name,
  password: "third-pass-12",
});
ok("login after change", s === 200, d);

// ---- profiles, presence and friends
const friendName = `friend${Date.now() % 1e6}`;
[s, d] = await call("/themes/api/identity/api/register", {
  username: friendName,
  password: "longenough1",
});
const buddy = d;
const A = "/themes/api/social";
[s, d] = await call(`${A}/u/${name.toUpperCase()}`);
ok(
  "public profile by username, any case",
  s === 200 && d.handle === name.toLowerCase() && d.counts && d.isOwner === false,
  d,
);
[s, d] = await call(`${A}/u/nobody-${name}`);
ok("unknown profile", s === 404, d);
[s, d] = await call(`${A}/me/profile`, { alias: "x" }, null, "PATCH");
ok("profile edit needs sign-in", s === 401, d);
[s, d] = await call(
  `${A}/me/profile`,
  {
    alias: "  Tester\u202e Name  ",
    slogan: "hi",
    presence: "dnd",
    watching: {
      kind: "watching",
      title: "Dune",
      metaId: "tt1160419",
      posterUrl: "https://evil.example/x.png",
      paused: false,
    },
  },
  recovered.token,
  "PATCH",
);
ok(
  "profile edit cleans text, drops foreign poster",
  s === 200 &&
    d.alias === "Tester Name" &&
    d.watching.title === "Dune" &&
    !d.watching.posterUrl &&
    d.presence === "dnd" &&
    d.isOwner,
  d,
);
[s, d] = await call(`${A}/u/${name}`);
ok(
  "others see presence, but not what is on before it is shared",
  s === 200 && d.online === true && !d.watching,
  d,
);
[s, d] = await call(
  `${A}/u/me/stats`,
  { watched: 12, moviesWatched: 5, episodesWatched: 7, minutesWatched: 600, mangaRead: 4 },
  recovered.token,
);
ok("stats stored", s === 200, d);
[s, d] = await call(
  `${A}/activity`,
  {
    items: [
      {
        kind: "watched",
        metaId: "tt1",
        mediaType: "movie",
        title: "One",
        poster: "https://image.tmdb.org/t/p/w185/a.jpg",
        at: Date.now(),
      },
      { kind: "hacked", metaId: "tt2", title: "Two", at: 1 },
    ],
  },
  recovered.token,
);
ok("activity keeps valid items only", s === 200 && d.stored === 1, d);
[s, d] = await call(`${A}/u/${name}/activity`);
ok("activity is hidden by default", s === 200 && d.length === 0, d);
[s, d] = await call(`${A}/u/${name}`);
ok("the page says so", d.activityPublic === false && d.shareActivity === false, d);
[s, d] = await call(`${A}/u/${name}/activity`, null, recovered.token);
ok("its owner sees it", s === 200 && d.length === 1, d);
[s, d] = await call(`${A}/me/profile`, { shareActivity: true }, recovered.token, "PATCH");
[s, d] = await call(`${A}/u/${name}/activity`);
const [, seen] = await call(`${A}/u/${name}`);
ok("so does what is on", seen.watching?.title === "Dune", seen);
ok(
  "activity shows once shared",
  s === 200 && d.length === 1 && d[0].title === "One" && d[0].posterUrl,
  d,
);
[s, d] = await call(`${A}/u/${name}`);
ok(
  "stats show on the page",
  d.counts.watched === 12 &&
    d.counts.hoursWatched === 10 &&
    d.counts.mangaRead === undefined &&
    d.level >= 1,
  d,
);
[s, d] = await call(`${A}/me/profile`, { shareActivity: false }, recovered.token, "PATCH");
[s, d] = await call(`${A}/u/${name}/activity`);
ok("activity can be hidden", s === 200 && d.length === 0, d);
[s, d] = await call(`${A}/friends/request`, { handle: name }, buddy.token);
const edge = d.edge;
ok("friend request", s === 200 && edge?.status === "pending", d);
[s, d] = await call(`${A}/friends/request`, { handle: friendName }, buddy.token);
ok("cannot befriend yourself", s === 400, d);
[s, d] = await call(`${A}/me/notifications`, null, recovered.token);
ok(
  "request notifies",
  d.unread === 1 &&
    d.notifications[0].type === "friend-request" &&
    d.notifications[0].entityId === edge.id,
  d,
);
[s, d] = await call(`${A}/friends/pending`, null, recovered.token);
ok(
  "pending list",
  d.pending.length === 1 && d.pending[0].from.handle === friendName.toLowerCase(),
  d,
);
[s, d] = await call(`${A}/u/${name}`, null, buddy.token);
ok("viewer sees outgoing", d.friendStatus === "outgoing", d);
[s, d] = await call(`${A}/friends/${edge.id}/accept`, null, buddy.token);
ok("only the receiver can accept", s === 404, d);
[s, d] = await call(`${A}/friends/${edge.id}/accept`, {}, recovered.token);
ok("accept", s === 200 && d.edge.status === "friends", d);
[s, d] = await call(`${A}/friends`, null, buddy.token);
ok(
  "friends list both ways",
  d.friends.length === 1 && d.friends[0].handle === name.toLowerCase(),
  d,
);
[s, d] = await call(`${A}/u/${name}`, null, buddy.token);
ok("friend status and count", d.friendStatus === "friends" && d.counts.friends === 1, d);
[s, d] = await call(`${A}/me/profile`, { private: true }, recovered.token, "PATCH");
[s, d] = await call(`${A}/u/${name}`);
ok(
  "private profile shows nothing to strangers",
  d.private === true && d.counts.watched === 0 && !d.watching,
  d,
);
[s, d] = await call(`${A}/u/${name}`, null, buddy.token);
ok("private profile shows to friends", d.counts.watched === 12, d);
[s, d] = await call(`${A}/users/search?q=${friendName.slice(0, 8)}`, null, recovered.token);
ok(
  "search finds by prefix",
  d.users.some((u) => u.handle === friendName.toLowerCase()),
  d,
);
// ---- people rankings (a throwaway list, never the real ones)
[s, d] = await call(
  "/admin/rankings",
  { lists: { "selftest-acting-all": "[]" } },
  "wrong-key",
  "PUT",
);
ok("rankings upload needs the admin key", s === 401, d);
if (process.env.ADMIN_KEY) {
  const list = JSON.stringify([{ id: 1, rank: 1, name: "Test Person" }]);
  [s, d] = await call(
    "/admin/rankings",
    { lists: { "selftest-acting-all": list } },
    process.env.ADMIN_KEY,
    "PUT",
  );
  ok("rankings upload", s === 200 && d.stored === 1, d);
  [s, d] = await call("/rank/selftest-acting-all.json");
  ok("a ranking is public", s === 200 && d[0].name === "Test Person", d);
  [s, d] = await call(
    "/admin/rankings",
    { lists: { "bad key!": "[]" } },
    process.env.ADMIN_KEY,
    "PUT",
  );
  ok("odd list names are refused", s === 400, d);
  [s, d] = await call(
    "/admin/rankings",
    { lists: { "selftest-acting-all": "{not json" } },
    process.env.ADMIN_KEY,
    "PUT",
  );
  ok("a list that is not JSON is refused", s === 400, d);
  [s, d] = await call(
    "/admin/rankings",
    { lists: { "selftest-acting-all": "" } },
    process.env.ADMIN_KEY,
    "PUT",
  );
  ok("an empty text removes it", s === 200, d);
  [s, d] = await call("/rank/selftest-acting-all.json");
  ok("and it is gone", s === 404, d);
}
[s, d] = await call("/rank/..%2Fusers.json");
ok("ranking names are checked", s === 404, d);

// ---- collections sent to a friend
const shared = {
  id: "col-1",
  name: "Rainy day films",
  description: "For when it pours",
  items: [
    {
      id: "tt0111161",
      type: "movie",
      name: "The Shawshank Redemption",
      poster: "https://image.tmdb.org/t/p/w342/x.jpg",
    },
    { id: "tt0903747", type: "series", name: "Breaking Bad", poster: "https://evil.example/x.jpg" },
    { id: "", type: "movie", name: "no id" },
    { id: "x", type: "game", name: "wrong type" },
  ],
};
[s, d] = await call(`${A}/collections/send`, { handle: name, collection: shared });
ok("sending needs a sign-in", s === 401, d);
const stranger = `stranger${Date.now() % 1e6}`;
[s, d] = await call("/themes/api/identity/api/register", {
  username: stranger,
  password: "longenough1",
});
const outsider = d;
[s, d] = await call(`${A}/collections/send`, { handle: name, collection: shared }, outsider.token);
ok("only friends can send", s === 403 && d.error === "not_friends", d);
[s, d] = await call(`${A}/collections/send`, { handle: name, collection: shared }, buddy.token);
ok("send to a friend", s === 201 && d.id, d);
const shareId = d.id;
[s, d] = await call(`${A}/me/notifications`, null, recovered.token);
const note = d.notifications.find((n) => n.type === "collection-share");
ok(
  "the receiver is told",
  note && note.entityId === shareId && note.title.includes("Rainy day films"),
  d,
);
[s, d] = await call(`${A}/collections/share/${shareId}`, null, recovered.token);
ok(
  "receiver reads it",
  s === 200 &&
    d.from.handle === friendName.toLowerCase() &&
    d.collection.id === "col-1" &&
    d.collection.items.length === 2,
  d,
);
ok(
  "posters from unknown hosts are dropped",
  d.collection.items[1].poster === undefined && d.collection.items[0].poster,
  d,
);
[s, d] = await call(`${A}/collections/share/${shareId}`, null, buddy.token);
ok("the sender cannot read it back", s === 404, d);
[s, d] = await call(
  `${A}/collections/send`,
  { handle: name, collection: { ...shared, name: "n1gger list" } },
  buddy.token,
);
ok("bad words in the name are refused", s === 422 && d.error === "blocked_text", d);
[s, d] = await call(
  `${A}/collections/send`,
  { handle: name, collection: { ...shared, items: [] } },
  buddy.token,
);
ok("an empty collection is refused", s === 422, d);
[s, d] = await call(
  `${A}/collections/send`,
  {
    handle: name,
    collection: {
      ...shared,
      items: Array.from({ length: 101 }, (_, i) => ({ id: `t${i}`, type: "movie", name: "x" })),
    },
  },
  buddy.token,
);
ok("more than 100 titles refused", s === 422, d);
[s, d] = await call(
  `${A}/collections/send`,
  { handle: friendName, collection: shared },
  buddy.token,
);
ok("not to yourself", s === 404, d);
[s, d] = await call(
  `${A}/collections/send`,
  {
    handle: name,
    collection: {
      ...shared,
      id: "col-2",
      items: [
        { id: "md-1", type: "manga", name: "A manga" },
        {
          id: "tt0133093",
          type: "movie",
          name: "The Matrix",
          poster: "https://uploads.mangadex.org/covers/x.jpg",
        },
      ],
    },
  },
  buddy.token,
);
const noManga = d.id;
[s, d] = await call(`${A}/collections/share/${noManga}`, null, recovered.token);
ok(
  "manga titles and their artwork host are not sent",
  s === 200 &&
    d.collection.items.length === 1 &&
    d.collection.items[0].type === "movie" &&
    d.collection.items[0].poster === undefined,
  d,
);
await call(`${A}/collections/share/${noManga}/discard`, {}, recovered.token);
[s, d] = await call(`${A}/collections/share/${shareId}/discard`, {}, recovered.token);
ok("receiver discards", s === 200, d);
[s, d] = await call(`${A}/collections/share/${shareId}`, null, recovered.token);
ok("a discarded one is gone", s === 404, d);
[s, d] = await call(`${A}/me/notifications`, null, recovered.token);
ok("its notice is gone too", !d.notifications.some((n) => n.type === "collection-share"), d);
const png = new Uint8Array([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 1, 2, 3, 4]);
const up = async (bytes, token = recovered.token) => {
  const form = new FormData();
  form.set("avatar", new Blob([bytes]), "a.png");
  const r = await fetch(`${B}${A}/profile/avatar`, {
    method: "POST",
    headers: { Authorization: `Bearer ${token}` },
    body: form,
  });
  return [r.status, await r.json().catch(() => null)];
};
[s, d] = await up(new Uint8Array([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]));
ok("non-image refused", s === 400, d);
[s, d] = await up(png);
ok("avatar upload", s === 200 && d.avatarUrl, d);
const img = await fetch(d.avatarUrl);
ok(
  "avatar served safely",
  img.status === 200 &&
    img.headers.get("content-type") === "image/png" &&
    img.headers.get("x-content-type-options") === "nosniff",
  img.status,
);
[s, d] = await call(`${A}/profile/avatar/remove`, {}, recovered.token);
ok("avatar removed", s === 200 && !d.avatarUrl, d);
// ---- who sees what: private profiles in search, hidden accounts, the friends list choice
// `recovered` (private, friends with `buddy`) owns the profile; `outsider` knows no one.
{
  const handle = name.toLowerCase();
  const found = (res, h) => res.users?.some((u) => u.handle === h);
  [s, d] = await call(`${A}/users/search?q=${handle}`, null, outsider.token);
  ok("search hides a private profile from a stranger", s === 200 && !found(d, handle), d);
  [s, d] = await call(`${A}/users/search?q=${handle}`, null, recovered.token);
  ok("but the owner still finds their own", s === 200 && found(d, handle), d);
  [s, d] = await call(`${A}/users/search?q=${handle}`, null, buddy.token);
  ok("and an accepted friend of the owner finds it", s === 200 && found(d, handle), d);
  [s, d] = await call(`${A}/users/search?q=${friendName.toLowerCase()}`, null, outsider.token);
  ok("a profile that is not private is found", s === 200 && found(d, friendName.toLowerCase()), d);
  [s, d] = await call(`${A}/users/search?q=${handle}`);
  ok("search needs sign-in", s === 401, d);

  // The friends list choice. Private is off meanwhile so that only the choice decides.
  await call(`${A}/me/profile`, { private: false }, recovered.token, "PATCH");
  const listOf = async (viewer) => (await call(`${A}/u/${handle}/friends`, null, viewer))[1];
  const sees = (list) =>
    Array.isArray(list) && list.some((f) => f.handle === friendName.toLowerCase());
  [s, d] = await call(
    `${A}/me/profile`,
    { friendsVisibility: "only_me" },
    recovered.token,
    "PATCH",
  );
  ok("friends list can be set to only me", s === 200 && d.friendsVisibility === "only_me", d);
  ok("only_me: the owner sees the list", sees(await listOf(recovered.token)), null);
  ok("only_me: a friend sees nothing", (await listOf(buddy.token)).length === 0, null);
  ok("only_me: a stranger sees nothing", (await listOf(outsider.token)).length === 0, null);
  ok("only_me: nor does someone not signed in", (await listOf()).length === 0, null);
  [s, d] = await call(`${A}/u/${handle}`, null, buddy.token);
  ok("only_me: the page says the list is not public to a friend", d.friendsPublic === false, d);
  [s, d] = await call(`${A}/u/${handle}`, null, recovered.token);
  ok("only_me: but is for the owner", d.friendsPublic === true, d);
  [s, d] = await call(`${A}/friends`, null, recovered.token);
  ok("only_me: the owner's own friends route is unaffected", d.friends.length === 1, d);
  await call(`${A}/me/profile`, { friendsVisibility: "friends" }, recovered.token, "PATCH");
  ok("friends: a friend sees the list", sees(await listOf(buddy.token)), null);
  ok("friends: a stranger does not", (await listOf(outsider.token)).length === 0, null);
  await call(
    `${A}/me/profile`,
    { friendsVisibility: "everyone", private: true },
    recovered.token,
    "PATCH",
  );
  ok("everyone: a friend sees the list again", sees(await listOf(buddy.token)), null);
  ok(
    "a private profile still hides it from a stranger",
    (await listOf(outsider.token)).length === 0,
    null,
  );

  // A hidden account (a moderator's decision, see admin.ts): `outsider` is hidden for a while.
  const admin = process.env.ADMIN_KEY;
  if (!admin && !DB_DIR) {
    console.log("SKIP hidden accounts (set ADMIN_KEY or LOCAL_DB_DIR)");
  } else {
    const hide = async (on) => {
      if (admin)
        await call(
          "/themes/api/admin/profile",
          { handle: stranger, action: on ? "hide" : "unhide" },
          admin,
        );
      else
        sql(
          on
            ? `INSERT INTO moderation (account, hidden, at) VALUES ('${outsider.user.id}', 1, 0) ON CONFLICT(account) DO UPDATE SET hidden = 1;`
            : `DELETE FROM moderation WHERE account = '${outsider.user.id}';`,
        );
    };
    // Friends with `buddy` first, so there is a list to leave them out of.
    [s, d] = await call(`${A}/friends/request`, { handle: stranger }, buddy.token);
    [s, d] = await call(`${A}/friends/${d.edge.id}/accept`, {}, outsider.token);
    ok("a not yet hidden account befriends", s === 200 && d.edge.status === "friends", d);
    const buddyList = async (viewer) =>
      (await call(`${A}/u/${friendName}/friends`, null, viewer))[1];
    ok(
      "and is listed among the friends",
      (await buddyList(recovered.token)).some((f) => f.handle === stranger.toLowerCase()),
      null,
    );
    // What the account did while it was not hidden: a request to `recovered` (still pending, with
    // a notification), a picture, and a friend count that included it.
    [s, d] = await call(`${A}/friends/request`, { handle: name }, outsider.token);
    ok("a not yet hidden account asks recovered", s === 200 && d.edge?.status === "pending", d);
    const requestEdge = d.edge?.id;
    [s, d] = await up(png, outsider.token);
    ok("and has a picture", s === 200 && d.avatarUrl, d);
    const avatarOf = async () =>
      await fetch(`${B}${A}/avatar/${stranger.toLowerCase()}`).then((r) => r.status);
    ok("which is served", (await avatarOf()) === 200, null);
    const friendCountOf = async () =>
      (await call(`${A}/u/${friendName}`, null, recovered.token))[1];
    ok("it counts among the friend's friends", (await friendCountOf()).counts.friends === 2, null);
    const inbox = async () => (await call(`${A}/me/notifications`, null, recovered.token))[1];
    const fromHidden = (list) => list.notifications.some((n) => n.actorId === outsider.user.id);
    const before = await inbox();
    ok("its request notifies recovered", fromHidden(before) && before.unread > 0, before);
    await hide(true);
    [s, d] = await call(`${A}/u/${stranger}`, null, recovered.token);
    ok("a hidden account is not found by others", s === 404, d);
    [s, d] = await call(`${A}/u/${stranger}`, null, outsider.token);
    ok("but sees its own page", s === 200 && d.isOwner === true, d);
    ok("which has no picture link while it is hidden", !("avatarUrl" in d), d);
    [s, d] = await call(`${A}/me/profile`, {}, outsider.token, "PATCH");
    ok("nor does an edit of its own profile answer one", s === 200 && !("avatarUrl" in d), d);
    [s, d] = await call(`${A}/users/search?q=${stranger.toLowerCase()}`, null, buddy.token);
    ok("search leaves it out", s === 200 && !found(d, stranger.toLowerCase()), d);
    [s, d] = await call(`${A}/users/search?q=${stranger.toLowerCase()}`, null, outsider.token);
    ok("but not for itself", s === 200 && found(d, stranger.toLowerCase()), d);
    ok(
      "and its search card has no picture link",
      !("avatarUrl" in d.users.find((u) => u.handle === stranger.toLowerCase())),
      d,
    );
    [s, d] = await call(`${A}/users/search?q=${friendName.toLowerCase()}`, null, outsider.token);
    ok("it can still search for others", s === 200 && found(d, friendName.toLowerCase()), d);
    ok("its picture is not served", (await avatarOf()) === 404, null);
    ok(
      "a friend's list leaves it out",
      !(await buddyList(recovered.token)).some((f) => f.handle === stranger.toLowerCase()),
      null,
    );
    ok("and so does the friend's count", (await friendCountOf()).counts.friends === 1, null);
    [s, d] = await call(`${A}/friends`, null, buddy.token);
    ok(
      "so does the friend's own list",
      !d.friends.some((f) => f.handle === stranger.toLowerCase()),
      d,
    );
    [s, d] = await call(`${A}/friends/request`, { handle: stranger }, recovered.token);
    ok("nobody can ask it to be a friend", s === 404, d);

    // Notifications it caused before it was hidden disappear, and are not counted.
    const during = await inbox();
    ok("its old notification is not listed", !fromHidden(during), during);
    ok("nor counted as unread", during.unread === before.unread - 1, [
      before.unread,
      during.unread,
    ]);
    [s, d] = await call(`${A}/me/poll`, null, recovered.token);
    ok(
      "the poll agrees: not listed, not counted, no request",
      s === 200 &&
        !fromHidden(d) &&
        d.unread === during.unread &&
        !d.pending.some((p) => p.from.handle === stranger.toLowerCase()),
      d,
    );
    [s, d] = await call(`${A}/friends/${requestEdge}/accept`, {}, recovered.token);
    ok("a request from it cannot be accepted", s === 404, d);
    [s, d] = await call(`${A}/friends`, null, recovered.token);
    ok("and leaves no friend", !d.friends.some((f) => f.handle === stranger.toLowerCase()), d);

    // It cannot reach its friend: no collection, and no request once the friendship is gone.
    const buddyInbox = async () => (await call(`${A}/me/notifications`, null, buddy.token))[1];
    const buddyBefore = (await buddyInbox()).notifications.length;
    [s, d] = await call(
      `${A}/collections/send`,
      { handle: friendName, collection: shared },
      outsider.token,
    );
    ok("a hidden sender cannot send a collection", s === 404 && d.error === "not_found", d);
    ok(
      "and the friend is not told",
      (await buddyInbox()).notifications.length === buddyBefore,
      null,
    );
    // Nobody can remove a friend who is hidden (it answers like a handle nobody has) until it is
    // unhidden; the friendship is left as it was.
    [s, d] = await call(`${A}/friends/remove`, { handle: stranger }, buddy.token);
    ok("a hidden friend cannot be removed", s === 404 && d.error === "not_found", d);
    [s, d] = await call(`${A}/u/${friendName}`, null, outsider.token);
    ok("and is still a friend", d.friendStatus === "friends", d);
    await hide(false);
    [s, d] = await call(`${A}/friends/remove`, { handle: stranger }, buddy.token);
    ok("removed once visible again", s === 200 && d.ok === true, d);
    await hide(true);
    [s, d] = await call(`${A}/friends/request`, { handle: friendName }, outsider.token);
    ok("a hidden sender cannot send a request", s === 404 && d.error === "not_found", d);
    [s, d] = await call(`${A}/friends/pending`, null, buddy.token);
    ok(
      "which the receiver does not see",
      !d.pending.some((p) => p.from.handle === stranger.toLowerCase()),
      d,
    );
    ok("and is not told of", (await buddyInbox()).notifications.length === buddyBefore, null);
    // No edge was made: the account's own page says there is none.
    [s, d] = await call(`${A}/u/${friendName}`, null, outsider.token);
    ok("it left no edge", s === 200 && d.friendStatus === "none", d);

    // A signed-in person cannot tell a hidden username from one that does not exist: every route
    // that takes a handle answers the same for both (status and body).
    {
      const madeUp = `ghost${Date.now() % 1e6}`;
      const both = async (label, run) => {
        const hiddenAnswer = await run(stranger);
        const missingAnswer = await run(madeUp);
        ok(
          `a hidden handle answers like a missing one: ${label}`,
          hiddenAnswer[0] === 404 && JSON.stringify(hiddenAnswer) === JSON.stringify(missingAnswer),
          [hiddenAnswer, missingAnswer],
        );
      };
      await both("friend request", (h) =>
        call(`${A}/friends/request`, { handle: h }, recovered.token),
      );
      await both("friend remove", (h) =>
        call(`${A}/friends/remove`, { handle: h }, recovered.token),
      );
      await both("report", (h) =>
        call(`${A}/report`, { handle: h, reason: "spam" }, recovered.token),
      );
      await both("collection send", (h) =>
        call(`${A}/collections/send`, { handle: h, collection: shared }, recovered.token),
      );
      for (const part of ["", "/activity", "/friends", "/badges", "/comments"])
        await both(`page${part || " summary"}`, (h) =>
          call(`${A}/u/${h}${part}`, null, recovered.token),
        );
      await both("page for someone signed out", (h) => call(`${A}/u/${h}`));
      await both("picture", (h) =>
        fetch(`${B}${A}/avatar/${h}`).then(async (r) => [r.status, await r.json()]),
      );
      [s, d] = await call(`${A}/users/search?q=${stranger.toLowerCase()}`, null, recovered.token);
      const [ms, md] = await call(`${A}/users/search?q=${madeUp}`, null, recovered.token);
      ok(
        "a hidden handle answers like a missing one: search",
        s === 200 && ms === 200 && JSON.stringify(d) === JSON.stringify(md),
        [d, md],
      );
      // Nothing was recorded against the hidden account.
      if (admin) {
        [s, d] = await call("/themes/api/admin/reports", null, admin);
        ok(
          "and no report was made about it",
          s === 200 && !d.reports.some((r) => r.handle === stranger.toLowerCase()),
          d,
        );
      }
      // A visible handle still works on each of them.
      [s, d] = await call(`${A}/report`, { handle: friendName, reason: "spam" }, recovered.token);
      ok("a visible handle can still be reported", s === 201, d);
      [s, d] = await call(`${A}/friends/remove`, { handle: friendName }, recovered.token);
      ok("a visible friend can still be removed", s === 200 && d.ok === true, d);
      [s, d] = await call(`${A}/friends/request`, { handle: friendName }, recovered.token);
      ok("and asked again", s === 200 && d.edge?.status === "pending", d);
      [s, d] = await call(`${A}/friends/${d.edge.id}/accept`, {}, buddy.token);
      ok("and accepted", s === 200 && d.edge?.status === "friends", d);
      // The hidden account acting on itself keeps working as before.
      [s, d] = await call(`${A}/friends/remove`, { handle: friendName }, outsider.token);
      ok("the hidden account's own removal still answers ok", s === 200 && d.ok === true, d);
      [s, d] = await call(`${A}/report`, { handle: friendName, reason: "spam" }, outsider.token);
      ok("and its own report still goes through", s === 201, d);
    }

    // A request that was open when it was hidden cannot be accepted by it either.
    await hide(false);
    [s, d] = await call(`${A}/friends/request`, { handle: stranger }, buddy.token);
    const askedEdge = d.edge?.id;
    await hide(true);
    const askedBefore = (await buddyInbox()).notifications.length;
    [s, d] = await call(`${A}/friends/${askedEdge}/accept`, {}, outsider.token);
    ok("a hidden account cannot accept a request", s === 404, d);
    ok(
      "and the sender is not told",
      (await buddyInbox()).notifications.length === askedBefore,
      null,
    );
    [s, d] = await call(`${A}/friends`, null, buddy.token);
    ok("nor made a friend", !d.friends.some((f) => f.handle === stranger.toLowerCase()), d);
    [s, d] = await call(`${A}/u/${friendName}`, null, outsider.token);
    ok("the request is still only a request", d.friendStatus === "incoming", d);
    await call(`${A}/friends/remove`, { handle: stranger }, buddy.token);
    await hide(false);
    [s, d] = await call(`${A}/u/${stranger}`, null, recovered.token);
    ok("unhidden, it is found again", s === 200, d);
    ok("its picture is served again", (await avatarOf()) === 200, null);
    [s, d] = await call(`${A}/u/${stranger}`, null, outsider.token);
    ok("and its own page links the picture again", s === 200 && d.avatarUrl, d);
    [s, d] = await call(`${A}/users/search?q=${stranger.toLowerCase()}`, null, outsider.token);
    ok(
      "so does its search card",
      d.users.find((u) => u.handle === stranger.toLowerCase())?.avatarUrl,
      d,
    );
    ok("and its old notification is back", fromHidden(await inbox()), null);
    await call(`${A}/friends/${requestEdge}/decline`, {}, recovered.token);
  }
}
// ---- names in notifications follow a rename (the title is built when it is read)
{
  const admin = process.env.ADMIN_KEY;
  if (!DB_DIR) {
    console.log("SKIP names in notifications (set LOCAL_DB_DIR; ADMIN_KEY uses the real routes)");
  } else {
    const n = Date.now() % 1e6;
    // Three more sign-ups than the 10 an hour one address may make: start the count again.
    sql("DELETE FROM attempts WHERE key LIKE 'signup:%';");
    const make = async (username) => {
      const [status, body] = await call("/themes/api/identity/api/register", {
        username,
        password: "longenough1",
      });
      ok(`${username} signs up`, status === 201, body);
      return body;
    };
    const setAlias = (who, body) => call(`${A}/me/profile`, body, who.token, "PATCH");
    // `sender` shares a collection with `reader` and `asker` asks `reader` to be friends, so the
    // reader holds one notice of each kind that names a person and keeps both unanswered.
    const sender = await make(`nmsnd${n}`);
    const reader = await make(`nmrdr${n}`);
    const asker = await make(`nmask${n}`);
    const oldAlias = `Oldalias${n}`;
    const askerAlias = `Askalias${n}`;
    [s, d] = await setAlias(sender, { alias: oldAlias });
    ok("the sender picks an alias", s === 200 && d.alias === oldAlias, d);
    await setAlias(asker, { alias: askerAlias });
    [s, d] = await call(`${A}/friends/request`, { handle: `nmrdr${n}` }, sender.token);
    [s, d] = await call(`${A}/friends/${d.edge.id}/accept`, {}, reader.token);
    ok("the reader accepts", s === 200, d);
    [s, d] = await call(
      `${A}/collections/send`,
      { handle: `nmrdr${n}`, collection: shared },
      sender.token,
    );
    ok("the sender shares a collection", s === 201, d);
    const shareNoteId = d.id;
    [s, d] = await call(`${A}/friends/request`, { handle: `nmrdr${n}` }, asker.token);
    const askEdge = d.edge?.id;
    const inboxOf = async (who) => (await call(`${A}/me/notifications`, null, who.token))[1];
    const pollOf = async (who) => (await call(`${A}/me/poll`, null, who.token))[1];
    const titles = (list) => list.notifications.map((x) => x.title).sort();
    const expected = (senderName, askerName) =>
      [
        `${askerName} sent you a friend request`,
        `${senderName} sent you a collection: ${shared.name}`,
      ].sort();
    const is = (list, senderName, askerName) =>
      JSON.stringify(titles(list)) === JSON.stringify(expected(senderName, askerName));
    let inbox = await inboxOf(reader);
    ok("the titles read as they always did", is(inbox, oldAlias, askerAlias), titles(inbox));
    const share = inbox.notifications.find((x) => x.type === "collection-share");
    const ask = inbox.notifications.find((x) => x.type === "friend-request");
    ok(
      "and keep their fields",
      share?.read === false &&
        share.actorId === sender.user.id &&
        share.entityId === shareNoteId &&
        typeof share.createdAt === "string" &&
        ask?.actorId === asker.user.id &&
        ask.entityType === "friendEdge" &&
        ask.entityId === askEdge &&
        inbox.unread === 2,
      inbox,
    );
    ok(
      "the sender's acceptance notice names the reader",
      (await inboxOf(sender)).notifications.some(
        (x) => x.title === `nmrdr${n} accepted your friend request`,
      ),
      await inboxOf(sender),
    );

    // The sender changes their own display name: first as alias, then as displayName.
    const ownAlias = `Ownalias${n}`;
    await setAlias(sender, { alias: ownAlias });
    inbox = await inboxOf(reader);
    ok("a changed alias shows in the list", is(inbox, ownAlias, askerAlias), titles(inbox));
    ok("the old alias is nowhere in it", !JSON.stringify(inbox).includes(oldAlias), inbox);
    let poll = await pollOf(reader);
    ok(
      "the poll agrees",
      is(poll, ownAlias, askerAlias) && !JSON.stringify(poll).includes(oldAlias),
      poll,
    );
    const viaName = `Vianame${n}`;
    await setAlias(sender, { displayName: viaName });
    ok("so does the displayName spelling", is(await inboxOf(reader), viaName, askerAlias), null);
    // The reader's own new name shows in what the sender was told.
    await setAlias(reader, { alias: `Readalias${n}` });
    ok(
      "the reader's new alias shows in the sender's notice",
      (await inboxOf(sender)).notifications.some(
        (x) => x.title === `Readalias${n} accepted your friend request`,
      ),
      await inboxOf(sender),
    );

    // The operator renames or resets an account: the name it had does not come back.
    await setAlias(sender, { alias: oldAlias });
    let renamed;
    if (admin) {
      [s, d] = await call(
        "/themes/api/admin/profile",
        { handle: `nmsnd${n}`, action: "rename" },
        admin,
      );
      ok("the operator renames the sender", s === 200 && d.username, d);
      renamed = d.username;
    } else {
      renamed = `user${n}ab`;
      sql(
        `UPDATE users SET username = '${renamed}', username_key = '${renamed}' WHERE id = '${sender.user.id}'; UPDATE profiles SET alias = NULL WHERE account = '${sender.user.id}'; INSERT INTO notifications (id, account, type, actor, entity_id, title, at) VALUES ('mod-${n}', '${sender.user.id}', 'moderation', NULL, NULL, 'Your username was changed to ${renamed} because it broke the rules. Sign in with the new name.', ${Date.now()});`,
      );
    }
    inbox = await inboxOf(reader);
    ok("after a rename the titles use the new name", is(inbox, renamed, askerAlias), titles(inbox));
    poll = await pollOf(reader);
    ok(
      "the old alias and username are nowhere in the list or the poll",
      ![inbox, poll].some((x) => {
        const text = JSON.stringify(x);
        return text.includes(oldAlias) || text.includes(`nmsnd${n}`);
      }),
      [inbox, poll],
    );
    const modNotes = (await inboxOf(sender)).notifications.filter((x) => x.type === "moderation");
    ok(
      "a notice without a person keeps its text",
      modNotes.length === 1 &&
        modNotes[0].title ===
          `Your username was changed to ${renamed} because it broke the rules. Sign in with the new name.` &&
        modNotes[0].actorId === undefined,
      modNotes,
    );
    // A reset clears the alias, so the title falls back to the username.
    if (admin) {
      [s, d] = await call(
        "/themes/api/admin/profile",
        { handle: `nmask${n}`, action: "reset" },
        admin,
      );
      ok("the operator resets the asker", s === 200, d);
    } else {
      sql(`UPDATE profiles SET alias = NULL WHERE account = '${asker.user.id}';`);
    }
    inbox = await inboxOf(reader);
    ok("after a reset the title uses the username", is(inbox, renamed, `nmask${n}`), titles(inbox));
    ok("and the cleared alias is gone", !JSON.stringify(inbox).includes(askerAlias), inbox);
  }
}
// Every 429 says when to try again.
{
  let last;
  for (let i = 0; i < 40 && last?.status !== 429; i += 1) {
    const form = new FormData();
    form.set("avatar", new Blob([png]), "a.png");
    last = await fetch(`${B}${A}/profile/avatar`, {
      method: "POST",
      headers: { Authorization: `Bearer ${recovered.token}` },
      body: form,
    });
    await last.arrayBuffer();
  }
  const wait = Number(last.headers.get("retry-after"));
  ok(
    "a social limit answers 429 with Retry-After",
    last.status === 429 && Number.isInteger(wait) && wait > 0 && wait <= 86400,
    [last.status, last.headers.get("retry-after")],
  );
}
[s, d] = await call(`${A}/friends/remove`, { handle: friendName }, recovered.token);
[s, d] = await call(`${A}/friends`, null, buddy.token);
ok("unfriend", d.friends.length === 0, d);

// ---- the combined poll
[s, d] = await call(`${A}/me/poll`);
ok("the poll needs sign-in", s === 401, d);
{
  const [, notes] = await call(`${A}/me/notifications`, null, recovered.token);
  const [, pend] = await call(`${A}/friends/pending`, null, recovered.token);
  [s, d] = await call(`${A}/me/poll`, null, recovered.token);
  ok(
    "the poll carries what both old routes answer",
    s === 200 &&
      JSON.stringify(d.notifications) === JSON.stringify(notes.notifications) &&
      d.unread === notes.unread &&
      JSON.stringify(d.pending) === JSON.stringify(pend.pending),
    d,
  );
}
[s, d] = await call(
  `${A}/me/profile`,
  { private: false, shareActivity: true },
  recovered.token,
  "PATCH",
);

// ---- many friends and requests: one answer must not cost a query per person (a request may
// make 50), and must not carry anyone's picture. Needs LOCAL_DB_DIR to write the rows.
if (!DB_DIR) {
  console.log(
    "SKIP many friends and the poll touching seen (set LOCAL_DB_DIR to the --persist-to directory)",
  );
} else {
  const me = first.user.id;
  const run = Date.now() % 1e6;
  // A statement may not be longer than 100 KB, so the picture is built by SQLite: 170,000 characters.
  const bigPicture = "' || hex(zeroblob(85000)) || '";
  const rows = [];
  const person = (id, uname, i, status) => {
    const avatar = i % 4 === 0 ? `('${bigPicture}')` : "NULL";
    rows.push(
      `INSERT INTO users (id, username, username_key, salt, hash, iterations, recovery, created) VALUES ('${id}', '${uname}', '${uname.toLowerCase()}', '', '', 0, '', '2026-01-01T00:00:00.000Z');`,
      `INSERT INTO profiles (account, alias, slogan, presence, seen, avatar, avatar_at) VALUES ('${id}', 'Seed ${i}', 'hello', 'online', ${i % 2 ? 0 : Date.now()}, ${avatar}, ${i % 4 === 0 ? 5 : 0});`,
    );
    if (status === "friends") {
      const [a, b] = i % 2 ? [me, id] : [id, me];
      rows.push(
        `INSERT INTO friends (id, a, b, status, at) VALUES ('e-${id}', '${a}', '${b}', 'friends', ${i});`,
      );
    } else {
      rows.push(
        `INSERT INTO friends (id, a, b, status, at) VALUES ('e-${id}', '${id}', '${me}', 'pending', ${1_000_000 + i});`,
      );
    }
  };
  for (let i = 0; i < 40; i += 1) person(`seedf-${run}-${i}`, `Sf${run}x${i}`, i, "friends");
  for (let i = 0; i < 40; i += 1) person(`seedr-${run}-${i}`, `Sr${run}x${i}`, i, "pending");
  rows.push(`INSERT INTO moderation (account, hidden, at) VALUES ('seedf-${run}-39', 1, 0);`);
  rows.push(
    `INSERT INTO friends (id, a, b, status, at) VALUES ('m-${run}', '${buddy.user.id}', 'seedf-${run}-1', 'friends', 1);`,
  );
  sql(rows.join("\n"));

  [s, d] = await call(`${A}/friends`, null, recovered.token);
  ok(
    "40 friends are listed (a hidden one left out)",
    s === 200 && d.friends?.length === 39 && d.friends.every((f) => f.handle && f.alias),
    [s, d.error, d.friends?.length],
  );
  const cards = d.friends ?? [];
  if (queries === null)
    console.log("SKIP query budgets (start the server with --var COUNT_QUERIES:1)");
  else ok("a friends list costs a handful of queries, not some per friend", queries <= 6, queries);
  ok(
    "cards carry a picture link only for those with a picture, never the picture",
    cards.length === 39 &&
      cards.every((f) => !("avatar" in f)) &&
      cards.filter((f) => f.avatarUrl).length === 10 &&
      cards.find((f) => f.handle === `sf${run}x0`)?.avatarUrl.includes(`/avatar/sf${run}x0?v=5`) &&
      JSON.stringify(cards).length < 39 * 700,
    [cards.filter((f) => f.avatarUrl).length, JSON.stringify(cards).length],
  );
  ok(
    "presence comes from how recently each was seen",
    cards.find((f) => f.handle === `sf${run}x2`)?.online === true &&
      cards.find((f) => f.handle === `sf${run}x3`)?.online === false &&
      cards.find((f) => f.handle === `sf${run}x3`)?.presence === "offline",
    cards.slice(0, 4),
  );
  [s, d] = await call(`${A}/u/${name}/friends`, null, buddy.token);
  if (queries !== null)
    ok("another person's list costs a handful of queries", queries <= 8, queries);
  ok(
    "a viewer sees the list with who they share",
    s === 200 &&
      d.length === 39 &&
      d
        .filter((f) => f.mutual)
        .map((f) => f.handle)
        .join() === `sf${run}x1`,
    [s, d.length, d.error],
  );
  [s, d] = await call(`${A}/friends/pending`, null, recovered.token);
  if (queries !== null) ok("the requests cost a handful of queries", queries <= 4, queries);
  ok(
    "40 requests are listed, newest first, within 100",
    s === 200 &&
      d.pending.length === 40 &&
      d.pending[0].from.handle === `sr${run}x39` &&
      d.pending[0].edgeId === `e-seedr-${run}-39` &&
      !d.pending[0].from.avatarUrl &&
      d.pending.find((p) => p.from.handle === `sr${run}x0`)?.from.avatarUrl &&
      typeof d.pending[0].createdAt === "string",
    [s, d.error, d.pending?.length],
  );
  [s, d] = await call(`${A}/users/search?q=sf${run}x`, null, recovered.token);
  ok("search returns eight people", s === 200 && d.users?.length === 8, [
    s,
    d.error,
    d.users?.length,
  ]);
  if (queries !== null) ok("a search costs a handful of queries", queries <= 8, queries);
  // Presence on the page depends on `seen`; the poll must keep it fresh while the app is open.
  sql(`UPDATE profiles SET seen = 1 WHERE account = '${me}';`);
  [s, d] = await call(`${A}/u/${name}`);
  ok("a stale account shows offline", d.online === false, d.online);
  [s, d] = await call(`${A}/me/poll`, null, recovered.token);
  ok("a poll without active=1 answers", s === 200 && d.pending.length === 40, [s, d.error]);
  [s, d] = await call(`${A}/u/${name}`);
  ok("and does not mark the account as seen", d.online === false, d.online);
  [s, d] = await call(`${A}/me/poll?active=1`, null, recovered.token);
  ok("polling with many requests answers", s === 200 && d.pending.length === 40, [s, d.error]);
  if (queries !== null) ok("a poll costs a handful of queries", queries <= 6, queries);
  [s, d] = await call(`${A}/u/${name}`);
  ok("and the poll marks the account as seen", d.online === true, d.online);
}

// ---- moderation and reports
for (const bad of ["fuck_you99", "N1gg3r", "s.h.i.t", "admin", "Harbor_Support", "a55"]) {
  [s, d] = await call("/themes/api/identity/api/register", {
    username: bad,
    password: "longenough1",
  });
  ok(
    `name refused: ${bad}`,
    s === 422 && ["reserved", "profanity", "invalid", "too-short"].includes(d.message),
    d,
  );
}
for (const fine of ["grape.fan", "Nazir_77", "torpedo", "spicegirl", "classic_cinema"]) {
  [s, d] = await call("/themes/api/identity/api/register", {
    username: fine + (Date.now() % 1e5),
    password: "longenough1",
  });
  ok(`name allowed: ${fine}`, s === 201, d);
}
[s, d] = await call(`${A}/me/profile`, { slogan: "what the f u c k" }, buddy.token, "PATCH");
ok("profile text is checked", s === 422 && d.error === "blocked_text", d);
[s, d] = await call(`${A}/report`, {
  handle: name,
  reason: "offensive-content",
  details: "rude slogan",
});
ok("report needs sign-in", s === 401, d);
[s, d] = await call(`${A}/report`, { handle: friendName, reason: "spam" }, buddy.token);
ok("cannot report yourself", s === 400, d);
[s, d] = await call(
  `${A}/report`,
  { handle: name, reason: "offensive-content", details: "rude slogan" },
  buddy.token,
);
ok("report", s === 201, d);
[s, d] = await call(`${A}/report`, { handle: name, reason: "spam" }, buddy.token);
ok("a second open report is not duplicated", s === 200 && d.duplicate === true, d);
if (process.env.ADMIN_KEY) {
  const admin = process.env.ADMIN_KEY;
  [s, d] = await call("/themes/api/admin/reports", null, "wrong");
  ok("admin list needs the key", s === 401, d);
  [s, d] = await call("/themes/api/admin/reports", null, admin);
  ok(
    "admin sees the report",
    s === 200 &&
      d.reports.some((r) => r.handle === name.toLowerCase() && r.reason === "offensive-content"),
    d,
  );
  [s, d] = await call("/themes/api/admin/profile", { handle: name, action: "hide" }, admin);
  ok("hide", s === 200, d);
  [s, d] = await call(`${A}/u/${name}`, null, buddy.token);
  ok("a hidden profile is not found", s === 404, d);
  [s, d] = await call(`${A}/u/${name}`, null, recovered.token);
  ok("the owner still sees it", s === 200, d);
  [s, d] = await call(`${A}/me/notifications`, null, recovered.token);
  ok(
    "the owner is told",
    d.notifications.some((n) => n.type === "moderation"),
    d,
  );
  [s, d] = await call("/themes/api/admin/profile", { handle: name, action: "unhide" }, admin);
  [s, d] = await call("/themes/api/admin/profile", { handle: name, action: "rename" }, admin);
  ok("rename", s === 200 && /^user[a-z0-9]+$/.test(d.username), d);
  const renamed = d.username;
  [s, d] = await call("/themes/api/identity/api/login", {
    username: name,
    password: "third-pass-12",
  });
  ok("the old name no longer signs in", s === 401, d);
  [s, d] = await call("/themes/api/identity/api/login", {
    username: renamed,
    password: "third-pass-12",
  });
  ok("the new name signs in", s === 200, d);
  [s, d] = await call("/themes/api/admin/cleanup", {}, admin);
  ok("cleanup runs and keeps what is recent", s === 200 && typeof d.reports === "number", d);
  [s, d] = await call("/themes/api/admin/reports?status=done", null, admin);
  ok(
    "a report just closed is still kept",
    s === 200 && d.reports.some((r) => r.handle === name.toLowerCase()),
    d,
  );
  [s, d] = await call("/themes/api/admin/blocked", { add: ["zzzquux"] }, admin, "PUT");
  ok("a word is added without a deploy", s === 200, d);
  [s, d] = await call("/themes/api/identity/api/register", {
    username: "my_zzzquux_1",
    password: "longenough1",
  });
  ok("the added word blocks a name", s === 422, d);
  await call("/themes/api/admin/blocked", { remove: ["zzzquux"] }, admin, "PUT");
}
// ---- deleting an account: its owner, with the password, and nothing of it left behind
{
  const gone = "/themes/api/auth/delete-account";
  const id = buddy.user.id;
  await call(
    "/sync/v1/push",
    { writes: [{ key: "account:profiles", baseRev: 0, value: { profiles: [] } }] },
    buddy.token,
  );
  await call(`${A}/report`, { handle: friendName, reason: "spam" }, outsider.token);
  [s, d] = await call(gone, { password: "longenough1" });
  ok("deleting an account needs sign-in", s === 401, d);
  [s, d] = await call(gone, { password: "wrong-password" }, buddy.token);
  ok(
    "a wrong password deletes nothing, and is not mistaken for signed out",
    s === 403 && d.error === "bad_credentials",
    d,
  );
  [s, d] = await call(gone, {}, buddy.token);
  ok("nor does no password", s === 409 || s === 403, d);
  [s, d] = await call("/themes/api/identity/api/me", null, buddy.token);
  ok("the account is still there", s === 200 && d.user.id === id, d);
  [s, d] = await call(gone, { password: "longenough1" }, buddy.token);
  ok("the owner deletes the account", s === 200 && d.ok === true, d);
  [s, d] = await call("/themes/api/identity/api/me", null, buddy.token);
  ok("its access token stops at once", s === 401 && d.error === "auth_required", d);
  [s, d] = await call("/sync/v1/state", null, buddy.token);
  ok("another device is told it is signed out, not that the account is empty", s === 401, d);
  [s, d] = await call(
    "/sync/v1/push",
    { writes: [{ key: "account:profiles", baseRev: 0, value: { profiles: [] } }] },
    buddy.token,
  );
  ok("and can store nothing more", s === 401, d);
  [s, d] = await call("/themes/api/identity/api/token/refresh", { refresh: buddy.refresh });
  ok("its sessions are over", s === 401 && d.error === "refresh_invalid", d);
  [s, d] = await call("/themes/api/identity/api/login", {
    username: friendName,
    password: "longenough1",
  });
  ok("it cannot sign in", s === 401 && d.error === "bad_credentials", d);
  [s, d] = await call(`${A}/u/${friendName}`);
  ok("its page is gone", s === 404, d);
  [s, d] = await call(`${A}/friends`, null, recovered.token);
  ok(
    "it is on nobody's friends list",
    s === 200 && !d.friends.some((f) => f.handle === friendName.toLowerCase()),
    d,
  );
  [s, d] = await call("/themes/api/identity/api/me", null, outsider.token);
  ok("other accounts are untouched", s === 200, d);
  if (DB_DIR) {
    const left = rowsOf(
      `SELECT (SELECT COUNT(*) FROM users WHERE id = '${id}')
        + (SELECT COUNT(*) FROM docs WHERE account = '${id}')
        + (SELECT COUNT(*) FROM sessions WHERE account = '${id}')
        + (SELECT COUNT(*) FROM profiles WHERE account = '${id}')
        + (SELECT COUNT(*) FROM activity WHERE account = '${id}')
        + (SELECT COUNT(*) FROM friends WHERE a = '${id}' OR b = '${id}')
        + (SELECT COUNT(*) FROM shares WHERE sender = '${id}' OR recipient = '${id}')
        + (SELECT COUNT(*) FROM notifications WHERE account = '${id}' OR actor = '${id}')
        + (SELECT COUNT(*) FROM moderation WHERE account = '${id}')
        + (SELECT COUNT(*) FROM reports WHERE body LIKE '%${id}%' OR json_extract(body, '$.handle') = '${friendName.toLowerCase()}') AS n,
        (SELECT COUNT(*) FROM reports WHERE kind = 'profile') AS reports`,
    )[0];
    ok("no row names the account any more", left.n === 0, left);
    ok("the report it sent stays, unsigned", left.reports > 0, left);
  } else console.log("SKIP rows left after a deletion (set LOCAL_DB_DIR)");
}
// Last, because it uses up the sign-in allowance for this address.
for (let i = 0; i < 12; i += 1)
  await call("/themes/api/identity/api/login", { username: "ghost" + name, password: "x" });
[s, d] = await call("/themes/api/identity/api/login", { username: "ghost" + name, password: "x" });
ok("repeated failures are limited", s === 429 && d.error === "rate_limited", d);
console.log(failed ? `${failed} FAILED` : "all passed");
process.exit(failed ? 1 : 0);
