// Tests for the limits on the lookups that need no sign-in (src/limits.ts). Local only: never point
// BASE at the production URL.
//
// Run against `npx wrangler dev --port 8788 --var TOKEN_KEY:local-test-key` after
// `npx wrangler d1 execute harbor-service --local --file schema.sql` (see README.md).
// Nothing here reaches TheTVDB or Simkl: the paths asked for are answered before that.
//
// Optional (the check behind it prints SKIP when it is off):
//   BASE_NO_LIMITS=http://127.0.0.1:8789   a second local server whose config has no [[ratelimits]]:
//       checks that everything is let through there.
import { readFileSync } from "node:fs";
const B = process.env.BASE ?? "http://127.0.0.1:8788";
const local = /^http:\/\/(127\.0\.0\.1|localhost)(:|\/|$)/;
for (const base of [B, process.env.BASE_NO_LIMITS])
  if (base && !local.test(base)) throw new Error("this suite is for a local server only");
let failed = 0;
const ok = (name, cond, got) => {
  if (!cond) failed += 1;
  console.log(cond ? "PASS" : "FAIL", name, cond ? "" : JSON.stringify(got));
};

const config = readFileSync(new URL("../wrangler.toml", import.meta.url), "utf8");
const limitOf = (name) =>
  Number(new RegExp(`name = "${name}"[^[]*limit = (\\d+), period = 60`).exec(config)?.[1]);

const ask = (path, from, base = B, init = {}) =>
  fetch(base + path, { ...init, headers: { "CF-Connecting-IP": from, ...init.headers } });
/** How many of `n` requests got each status, a few dozen at a time. */
const askMany = async (n, path, from, base = B) => {
  const seen = {};
  for (let left = n; left > 0; left -= 40)
    await Promise.all(
      Array.from({ length: Math.min(40, left) }, async (_, i) => {
        const r = await ask(typeof path === "string" ? path : path(left - i), from, base);
        await r.arrayBuffer();
        seen[r.status] = (seen[r.status] ?? 0) + 1;
      }),
    );
  return seen;
};
/** The local limiter's windows are the clock's minutes; a check must not run over the end of one. */
const roomInMinute = async (seconds) => {
  const left = 60 - ((Date.now() / 1000) % 60);
  if (left < seconds) await new Promise((r) => setTimeout(r, (left + 0.5) * 1000));
};
// Addresses reserved for testing; new ones for each run, so an earlier run has not used them up.
const run = Date.now() % 60000;
let last = 0;
const address = () =>
  `198.${18 + (run >> 15)}.${(run >> 7) & 255}.${((run & 127) + (last += 1)) % 256}`;

const groups = [
  { name: "TVDB_LIMIT", path: "/api/tvdb/images", status: 200 },
  { name: "IMDB_LIMIT", path: "/api/imdb/title/tt0903747", status: 200 },
  { name: "SIMKL_LIMIT", path: "/api/simkl/ratings", status: 200 },
  { name: "RANK_LIMIT", path: "/rank/manifest.json", status: 404 },
];

for (const { name, path, status } of groups) {
  const limit = limitOf(name);
  ok(`${name} is set in wrangler.toml`, limit > 0, limit);
  await roomInMinute(35);
  const from = address();
  const began = Date.now();
  const seen = await askMany(limit, path, from);
  ok(`${name}: ${limit} in a minute are answered`, seen[status] === limit, seen);
  const over = await ask(path, from);
  const body = await over.json().catch(() => null);
  const ms = Date.now() - began;
  ok(`${name}: the next is refused`, over.status === 429, [over.status, body, ms]);
  ok(`${name}: with the usual error`, body?.error === "rate_limited", body);
  const wait = Number(over.headers.get("retry-after"));
  ok(`${name}: it says how long to wait`, wait >= 1 && wait <= 60, wait);
  ok(
    `${name}: a web page can read the refusal`,
    over.headers.get("access-control-allow-origin") === "*",
    [...over.headers],
  );
  const alias = await ask(`/themes/api${path}`, from);
  ok(`${name}: the older spelling counts with it`, alias.status === 429, alias.status);
  const other = await ask(path, address());
  ok(`${name}: another address is not affected`, other.status === status, other.status);
  for (const next of groups.filter((g) => g.name !== name)) {
    const r = await ask(next.path, from);
    ok(`${name}: used up, ${next.path} still answers`, r.status === next.status, r.status);
  }
  const health = await ask("/health", from);
  ok(`${name}: used up, /health still answers`, health.status === 200, health.status);
  const signIn = await ask("/identity/api/login", from, B, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ username: "nobody", password: "x".repeat(43) }),
  });
  ok(`${name}: used up, signing in is not affected`, signIn.status !== 429, signIn.status);
  const preflight = await ask(path, from, B, { method: "OPTIONS" });
  ok(`${name}: used up, a preflight still answers`, preflight.status === 204, preflight.status);
}

{
  await roomInMinute(20);
  const limit = limitOf("TVDB_LIMIT");
  // A path that is not passed on is refused here, before TheTVDB is asked.
  const seen = await askMany(limit, (i) => `/api/tvdb/v4/none/${i}?x=${i}`, address());
  ok("different TVDB addresses are answered up to the limit", seen[404] === limit, seen);
  const from = address();
  await askMany(limit, (i) => `/api/tvdb/v4/none/${i}?x=${i}`, from);
  const r = await ask("/api/tvdb/v4/none/again?x=again", from);
  ok("and count together, whatever they ask for", r.status === 429, r.status);
}

{
  await roomInMinute(20);
  const limit = limitOf("RANK_LIMIT");
  const net = `2001:db8:${run.toString(16)}`;
  const path = "/rank/manifest.json";
  await askMany(limit / 2, path, `${net}:1:aaaa:bbbb:cccc:dddd`);
  await askMany(limit / 2, path, `${net}:1::7`);
  const same = await ask(path, `${net}:1:1:2:3:4`);
  ok("IPv6: one home's addresses count together", same.status === 429, same.status);
  const next = await ask(path, `${net}:2::7`);
  ok("IPv6: the next home is not affected", next.status === 404, next.status);
  // `::` can stand for zeros inside the first half too.
  await askMany(limit, path, `2001:db8::${run.toString(16)}:0:0:1`);
  const zeros = await ask(path, "2001:db8:0:0:5:6:7:8");
  ok("IPv6: shortened and full spellings are one home", zeros.status === 429, zeros.status);
}

if (process.env.BASE_NO_LIMITS) {
  for (const { name, path, status } of groups) {
    const n = limitOf(name) + 20;
    await roomInMinute(35);
    const seen = await askMany(n, path, address(), process.env.BASE_NO_LIMITS);
    ok(`without the binding: ${n} of ${path} are answered`, seen[status] === n, seen);
  }
} else console.log("SKIP a server without the binding (BASE_NO_LIMITS)");

console.log(failed ? `${failed} FAILED` : "ALL PASS");
process.exit(failed ? 1 : 0);
