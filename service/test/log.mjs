// Tests for the service's log (src/log.ts): one JSON line a request, route templates only, and
// nothing in it that says who asked. Local only. It starts and stops its own servers, on fresh
// databases in a temporary directory:
//
//     node test/log.mjs            (PORT=8803 and INSPECTOR_PORT=9403 unless given)
import { execFileSync, spawn } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { stripVTControlCharacters } from "node:util";
const ROOT = new URL("..", import.meta.url).pathname;
const PORT = process.env.PORT ?? "8803";
const INSPECTOR = process.env.INSPECTOR_PORT ?? "9403";
const B = `http://127.0.0.1:${PORT}`;
const TMP = mkdtempSync(join(tmpdir(), "harbor-log-"));
const DB = join(TMP, "db");
const ENV = { ...process.env, WRANGLER_SEND_METRICS: "false", WRANGLER_HIDE_BANNER: "true" };
let failed = 0;
const ok = (name, cond, got) => {
  if (!cond) failed += 1;
  console.log(cond ? "PASS" : "FAIL", name, cond ? "" : JSON.stringify(got));
};
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));
const sql = (...args) =>
  execFileSync(
    "npx",
    ["wrangler", "d1", "execute", "harbor-service", "--local", "--persist-to", DB, ...args],
    { cwd: ROOT, env: ENV, stdio: "pipe" },
  );

/** A local server and what it printed. `mark()` forgets what came before. */
async function serve(...args) {
  const child = spawn(
    "npx",
    ["wrangler", "dev", "--port", PORT, "--inspector-port", INSPECTOR, "--persist-to", DB, ...args],
    { cwd: ROOT, env: ENV, detached: true, stdio: ["ignore", "pipe", "pipe"] },
  );
  let out = "";
  let gone = false;
  child.stdout.on("data", (d) => (out += d));
  child.stderr.on("data", (d) => (out += d));
  const exited = new Promise((done) => child.on("exit", done)).then(() => (gone = true));
  const stop = async () => {
    // The whole group this script started: npx, wrangler and the runtime.
    if (!gone) process.kill(-child.pid, "SIGTERM");
    await exited;
  };
  for (let i = 0; !out.includes("Ready on"); i += 1) {
    if (gone || i > 240) {
      await stop();
      throw new Error(`The local server did not start:\n${out}`);
    }
    await sleep(250);
  }
  // Wrangler prints its own line for each request, address included; it is not the service's log.
  const printed = () =>
    stripVTControlCharacters(out)
      .split("\n")
      .filter((line) => !line.startsWith("[wrangler:"));
  const lines = () =>
    printed()
      .filter((line) => line.includes('{"event"'))
      .map((line) => JSON.parse(line.slice(line.indexOf('{"event"'))));
  return { stop, printed, lines, mark: () => (out = "") };
}
/** Waits until `count` lines are there, then a little longer for any that should not be. */
async function settled(read, count) {
  for (let i = 0; i < 40 && read().length < count; i += 1) await sleep(100);
  await sleep(400);
  return read();
}
const call = async (path, { method = "GET", body, token } = {}) => {
  const r = await fetch(B + path, {
    method,
    redirect: "manual",
    headers: {
      ...(body ? { "Content-Type": "application/json" } : {}),
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: body && JSON.stringify(body),
  });
  const text = await r.text();
  try {
    return [r.status, JSON.parse(text)];
  } catch {
    return [r.status, text];
  }
};

let server;
try {
  sql("--file", "schema.sql");
  // One stored piece that is not JSON: reading it fails in a way no route expects, and the
  // engine's own message quotes what was stored.
  sql("--command", "INSERT INTO imdb_shards (key, body) VALUES ('r/7', 'quotedsecret')");

  server = await serve("--var", "TOKEN_KEY:local-test-key");
  const requests = () => server.lines().filter((l) => l.event === "request");

  // ---------------------------------------------------------------- one line a request
  server.mark();
  const expected = [];
  const secrets = new Set(["quotedsecret", "hiddenquery", "longenough1", "127.0.0.1"]);
  const go = async (path, route, options = {}) => {
    const [status, body] = await call(path, options);
    expected.push({
      event: "request",
      route,
      method: options.method ?? "GET",
      status,
      ...(status >= 400 && body?.error ? { code: body.error } : {}),
    });
    return body;
  };
  const people = [];
  for (const username of [`Alicelog${Date.now() % 1e6}`, `Boblog${Date.now() % 1e6}`]) {
    const made = await go("/themes/api/identity/api/register", "/identity/api/register", {
      method: "POST",
      body: { username, password: "longenough1" },
    });
    people.push({ username, token: made.token });
    for (const s of [username, made.token, made.refresh, made.recoveryCode, made.user.id])
      secrets.add(s);
    secrets.add(made.refresh.split(".")[0]);
  }
  const [alice, bob] = people;
  await go("/identity/api/login", "/identity/api/login", {
    method: "POST",
    body: { username: alice.username, password: "wrong-password" },
  });
  await go("/health", "/health");
  await go("/", "/");
  await go("/health", "/health", { method: "OPTIONS" });
  await go("/sync/v1/state/", "/sync/v1/state", { token: alice.token });
  await go("/sync/v1/state", "/sync/v1/state");
  await go(`/themes/api/social/u/${alice.username}`, "/social/u/:name", { token: bob.token });
  await go(`/social/u/${alice.username}/friends?q=hiddenquery`, "/social/u/:name/friends");
  await go(`/social/avatar/${alice.username}?v=hiddenquery`, "/social/avatar/:name");
  await go(`/social/users/search?q=${alice.username}`, "/social/users/search", {
    token: bob.token,
  });
  await go("/social/friends/request", "/social/friends/request", {
    method: "POST",
    token: alice.token,
    body: { handle: bob.username },
  });
  const { pending } = await go("/social/friends/pending", "/social/friends/pending", {
    token: bob.token,
  });
  const asked = String(pending?.[0]?.id ?? "no-request-found");
  if (asked.length > 6) secrets.add(asked);
  await go(`/social/friends/${encodeURIComponent(asked)}/accept`, "/social/friends/:id/accept", {
    method: "POST",
    token: bob.token,
    body: {},
  });
  await go("/social/collections/share/shareidvalue", "/social/collections/share/:id", {
    token: bob.token,
  });
  secrets.add("shareidvalue");
  const tv = await go("/tv/handover", "/tv/handover", {
    method: "POST",
    body: {
      pub: "publickeyvalue",
      mac: "macvalue",
      ask: JSON.stringify({
        kind: "text",
        title: "t",
        hint: "h",
        fields: [{ key: "k", label: "l" }],
      }),
    },
  });
  for (const s of [tv.id, tv.key, "publickeyvalue", "macvalue"]) secrets.add(s);
  await go(`/tv/handover/${tv.id}`, "/tv/handover/:id");
  await go(`/tv/handover/${tv.id}/answer`, "/tv/handover/:id/answer", { method: "POST", body: {} });
  await go(`/tv/oauth/mal/start?h=${tv.id}`, "/tv/oauth/mal/start");
  await go(`/tv/handover/${tv.id}`, "/tv/handover/:id", { method: "DELETE", token: tv.key });
  await go("/rank/manifest.json", "/rank/:list");
  await go("/api/tvdb/v4/nothing/here", "/api/tvdb/v4/*");
  await go(`/${alice.username}/of/nobody`, "other");
  await go(`/social/u/${alice.username}/unlisted`, "other");
  await go("/api/imdb/title/tt0000007", "/api/imdb/title/:id");

  const got = await settled(requests, expected.length);
  const key = (l) => [l.route, l.method, l.status, l.code ?? ""].join(" ");
  const both = [expected.map(key).sort(), got.map(key).sort()];
  ok(
    `each of ${expected.length} requests has its one line: route, method, status, code`,
    JSON.stringify(both[0]) === JSON.stringify(both[1]),
    both,
  );
  ok(
    "a line holds those, its time, and nothing else",
    got.every(
      (l) =>
        Number.isInteger(l.ms) &&
        l.ms >= 0 &&
        Object.keys(l).every((k) =>
          ["event", "route", "method", "status", "ms", "code"].includes(k),
        ),
    ),
    got,
  );
  ok(
    "a refused sign-in carries its code",
    got.some((l) => l.code === "bad_credentials"),
    got,
  );

  // ---------------------------------------------------------------- unexpected errors
  const errors = server.lines().filter((l) => l.event === "error");
  const e = errors[0];
  ok("an unexpected error has one line of its own", errors.length === 1, errors);
  ok(
    "with its route, name, message and stack",
    e?.route === "/api/imdb/title/:id" &&
      e.name === "SyntaxError" &&
      e.message.includes("<text>") &&
      e.stack.startsWith("    at "),
    e,
  );

  // ---------------------------------------------------------------- nothing personal
  const text = server.printed().join("\n").toLowerCase();
  const leaked = [...secrets].filter((s) => text.includes(String(s).toLowerCase()));
  ok(
    `none of ${secrets.size} names, ids, tokens and queries is in the output`,
    !leaked.length,
    leaked,
  );

  // ---------------------------------------------------------------- the daily job
  server.mark();
  await fetch(`${B}/cdn-cgi/handler/scheduled?cron=41+3+*+*+*`);
  const jobs = await settled(() => server.lines().filter((l) => l.event === "cleanup"), 1);
  ok("the daily cleanup writes its counts", jobs.length === 1 && jobs[0].reports === 0, jobs);

  // ---------------------------------------------------------------- the list of routes
  const known = new Set();
  for (const file of ["index", "content", "handover", "social"])
    for (const [, path] of readFileSync(join(ROOT, `src/${file}.ts`), "utf8").matchAll(
      /path === "(\/[^"]*)"/g,
    ))
      known.add(path);
  server.mark();
  for (const path of known) await call(path);
  const seen = (await settled(requests, known.size)).map((l) => l.route);
  const missing = [...known].filter((path) => !seen.includes(path));
  ok(
    `all ${known.size} fixed routes in the source have a name in the log`,
    !missing.length,
    missing,
  );
  await server.stop();

  // ---------------------------------------------------------------- no signing key
  server = await serve();
  server.mark();
  for (let i = 0; i < 2; i += 1) await call("/identity/api/me");
  await settled(requests, 2);
  const config = server.lines().filter((l) => l.event === "config");
  ok(
    "a missing TOKEN_KEY is said once",
    config.length === 1 && config[0].message.startsWith("TOKEN_KEY is not set"),
    config,
  );
  await server.stop();

  // ---------------------------------------------------------------- a log that fails
  writeFileSync(
    join(TMP, "broken.ts"),
    `import { WorkerEntrypoint } from "cloudflare:workers";
export { default } from ${JSON.stringify(join(ROOT, "src/index.ts"))};
export class LogSink extends WorkerEntrypoint { write() { throw new Error("log down"); } }`,
  );
  writeFileSync(
    join(TMP, "wrangler.toml"),
    readFileSync(join(ROOT, "wrangler.toml"), "utf8").replace("src/index.ts", "broken.ts"),
  );
  server = await serve("-c", join(TMP, "wrangler.toml"), "--var", "TOKEN_KEY:local-test-key");
  server.mark();
  const answers = [
    await call("/health"),
    await call("/rank/none.json"),
    await call("/api/imdb/title/tt7"),
  ];
  ok(
    "requests are answered the same when the log fails",
    JSON.stringify(answers) ===
      JSON.stringify([
        [200, { ok: true }],
        [404, { error: "not_found" }],
        [500, { error: "server_error" }],
      ]),
    answers,
  );
  await sleep(500);
  ok("and nothing is written in its place", server.lines().length === 0, server.lines());
} finally {
  await server?.stop();
  rmSync(TMP, { recursive: true, force: true });
}
console.log(failed ? `${failed} FAILED` : "all passed");
process.exit(failed ? 1 : 0);
