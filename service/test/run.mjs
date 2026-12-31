// Runs every suite in this folder, each against its own `wrangler dev` on a new, empty database.
// Local only: BASE is always a server started here, and .dev.vars is never read.
//
//   node test/run.mjs              every suite (needs node 22.18+ and `pnpm install` in service/)
//   node test/run.mjs handover     only the suites named
//   node test/run.mjs --jobs 4     so many side by side; each one's output comes when it is done
//
// A new suite is a file here plus an entry in SUITES; a file without one fails the run, so no suite
// can sit here unrun. An entry whose file isn't here yet is only mentioned. What an entry can say,
// all of it optional:
//   vars     the server's `--var` values
//   env      environment for the suite itself (BASE and LOCAL_DB_DIR are always set)
//   ports    names of extra free ports: the suite gets each as an environment variable, and
//            "{NAME}" in vars, env and args is replaced by the number
//   args     more flags for `wrangler dev`, such as "--test-scheduled"
//   more     more servers on the same database, by the environment variable that names each:
//              withoutVars     vars this one starts without
//              withoutConfig   [[blocks]] of wrangler.toml this one starts without (and without args)
//   server   false: the suite starts what it needs itself
//   minutes  how long the suite may take (10)
import { spawn } from "node:child_process";
import {
  closeSync,
  mkdtempSync,
  openSync,
  readdirSync,
  readFileSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { createServer } from "node:net";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";

const TOKEN_KEY = "local-test-key";
const SUITES = {
  "protocol.mjs": {
    vars: { TOKEN_KEY, ADMIN_KEY: "local-admin-key", COUNT_QUERIES: "1" },
    env: { ADMIN_KEY: "local-admin-key" },
    more: { BASE_NO_KEY: { withoutVars: ["TOKEN_KEY"] } },
  },
  "handover.mjs": { vars: { MAL_CLIENT_ID: "test-client" } },
  // Plays TheTVDB, Simkl and MyAnimeList itself, on a port of its own.
  "outbound.mjs": {
    ports: ["STUB_PORT"],
    vars: {
      TOKEN_KEY,
      TVDB_KEY: "test",
      MAL_CLIENT_ID: "test-client",
      TEST_UPSTREAM: "http://127.0.0.1:{STUB_PORT}",
      COUNT_QUERIES: "1",
    },
  },
  // Plays TMDB and TheTVDB itself, and runs the job that makes the lists.
  "titles.mjs": {
    ports: ["STUB_PORT"],
    args: ["--config", "wrangler.toml", "--config", "near/wrangler.toml"],
    more: { BASE_ALONE: { withoutConfig: ["services"] } },
    vars: {
      TOKEN_KEY,
      ADMIN_KEY: "local-admin-key",
      TVDB_KEY: "test",
      TMDB_KEY: "secret-key",
      TEST_UPSTREAM: "http://127.0.0.1:{STUB_PORT}",
    },
    env: { ADMIN_KEY: "local-admin-key" },
  },
  // Waits for new minutes of the clock.
  "limits.mjs": {
    vars: { TOKEN_KEY },
    more: { BASE_NO_LIMITS: { withoutConfig: ["ratelimits"] } },
    minutes: 20,
  },
  // These two start their own.
  "log.mjs": { server: false, ports: ["PORT", "INSPECTOR_PORT"] },
  "backup.mjs": { server: false },
  "pages.mjs": { server: false },
  // Accounts and sync against SQLite in memory, without a server.
  "database.mjs": { server: false },
};

const HERE = fileURLToPath(new URL(".", import.meta.url));
const SERVICE = fileURLToPath(new URL("..", import.meta.url));
const WRANGLER = join(SERVICE, "node_modules/.bin/wrangler");
const FIRST_PORT = Number(process.env.FIRST_PORT ?? 8810);

const { values: options, positionals } = parseArgs({
  allowPositionals: true,
  options: { jobs: { type: "string", default: "1" } },
});
const jobs = Math.max(1, Number(options.jobs) || 1);
const files = readdirSync(HERE).filter((f) => /\.[cm]?[jt]s$/.test(f) && f !== "run.mjs");
const unknown = files.filter((f) => !Object.hasOwn(SUITES, f));
if (unknown.length) {
  for (const f of unknown)
    console.error(`${f} has no entry in SUITES (test/run.mjs): it would not run`);
  process.exit(1);
}
for (const f of Object.keys(SUITES))
  if (!files.includes(f)) console.log(`${f} is in SUITES but not in service/test: nothing to run`);
const asked = positionals.map((a) => a.replace(/^.*\//, "").replace(/(\.mjs)?$/, ".mjs"));
const strangers = asked.filter((f) => !files.includes(f));
if (strangers.length) {
  console.error(`no such suite: ${strangers.join(", ")}`);
  process.exit(1);
}

// Without the keys that would let wrangler reach an account, whatever the shell has set.
const cleanEnv = Object.fromEntries(
  Object.entries(process.env).filter(([k]) => !/^(CLOUDFLARE_|CF_|BASE$|BASE_)/.test(k)),
);
Object.assign(cleanEnv, {
  WRANGLER_SEND_METRICS: "false",
  WRANGLER_HIDE_BANNER: "true",
  CI: "1",
  NO_COLOR: "1",
});

const running = new Set();
/** Its own process group, so that stopping it stops workerd too. */
const start = (command, args, stdio, env = cleanEnv) => {
  const child = spawn(command, args, { cwd: SERVICE, detached: true, stdio, env });
  child.ended = new Promise((done) => {
    child.on("error", (e) => done(String(e)));
    child.on("close", (code, signal) => done(code ?? signal));
  }).then((how) => {
    running.delete(child);
    return how;
  });
  running.add(child);
  return child;
};
const signal = (child, name) => {
  try {
    process.kill(-child.pid, name);
  } catch {
    // Already gone.
  }
};
const stop = async (child) => {
  signal(child, "SIGTERM");
  await Promise.race([child.ended, new Promise((go) => setTimeout(go, 5000))]);
  signal(child, "SIGKILL");
};
for (const name of ["SIGINT", "SIGTERM"])
  process.on(name, () => {
    for (const child of running) signal(child, "SIGKILL");
    process.exit(1);
  });

// No port is given out twice, so suites side by side don't meet.
let nextPort = FIRST_PORT;
const isFree = (port) =>
  new Promise((done) => {
    const probe = createServer();
    probe.on("error", () => done(false));
    probe.listen(port, "127.0.0.1", () => probe.close(() => done(true)));
  });
const freePort = async () => {
  while (nextPort < 65536) {
    const port = nextPort++;
    if (await isFree(port)) return port;
  }
  throw new Error("no free port");
};

/** wrangler.toml without some of its [[blocks]], written to `path`. */
const lesserConfig = (path, without) => {
  let dropping = false;
  const kept = readFileSync(join(SERVICE, "wrangler.toml"), "utf8")
    .split("\n")
    .filter((line) => {
      const block = /^\s*\[+([^\]]+)\]+/.exec(line);
      if (block) dropping = without.includes(block[1].trim());
      return !dropping;
    })
    .map((line) => line.replace(/^main = "(.*)"/, (_, main) => `main = "${join(SERVICE, main)}"`));
  writeFileSync(path, kept.join("\n"));
};

const serve = async (work, name, vars, args) => {
  const port = await freePort();
  const log = join(work, `${name}.log`);
  const out = openSync(log, "w");
  const child = start(
    WRANGLER,
    [
      "dev",
      "--local",
      "--ip",
      "127.0.0.1",
      "--port",
      String(port),
      "--inspector-port",
      "0",
      "--persist-to",
      join(work, "db"),
      "--env-file",
      join(work, "empty.env"),
      ...Object.entries(vars).flatMap(([k, v]) => ["--var", `${k}:${v}`]),
      ...args,
    ],
    ["ignore", out, out],
  );
  closeSync(out);
  let ended = null;
  child.ended.then((how) => (ended = how));
  const base = `http://127.0.0.1:${port}`;
  const until = Date.now() + 120_000;
  for (;;) {
    const up = await fetch(`${base}/health`, { signal: AbortSignal.timeout(5000) }).then(
      (r) => r.ok,
      () => false,
    );
    if (up) return { child, base, log };
    if (ended !== null || Date.now() > until) {
      const why = ended === null ? "not up in 2 minutes" : `it ended: ${ended}`;
      await stop(child);
      throw new Error(`${name} did not start (${why})\n${readFileSync(log, "utf8")}`);
    }
    await new Promise((go) => setTimeout(go, 250));
  }
};

const run = async (file) => {
  const suite = SUITES[file];
  const work = mkdtempSync(join(tmpdir(), "harbor-service-test-"));
  writeFileSync(join(work, "empty.env"), "");
  const servers = [];
  let text = `\n=== ${file}\n`;
  let shown = 0;
  const say = (part = "") => {
    text += part;
    if (jobs > 1) return;
    process.stdout.write(text.slice(shown));
    shown = text.length;
  };
  say();
  try {
    const ports = {};
    for (const name of suite.ports ?? []) ports[name] = String(await freePort());
    const fill = (value) => String(value).replace(/\{(\w+)\}/g, (all, name) => ports[name] ?? all);
    const filled = (values = {}) =>
      Object.fromEntries(Object.entries(values).map(([k, v]) => [k, fill(v)]));
    const vars = filled(suite.vars);
    const env = { ...cleanEnv, ...ports, ...filled(suite.env), LOCAL_DB_DIR: join(work, "db") };
    if (suite.server !== false) {
      const schema = start(
        WRANGLER,
        [
          "d1",
          "execute",
          "harbor-service",
          "--local",
          "--persist-to",
          join(work, "db"),
          "--file",
          "schema.sql",
          "--yes",
        ],
        ["ignore", "ignore", "pipe"],
      );
      let complaint = "";
      schema.stderr.on("data", (part) => (complaint += part));
      const how = await schema.ended;
      if (how !== 0) throw new Error(`schema.sql did not apply (${how})\n${complaint}`);
      const args = (suite.args ?? []).map(fill);
      servers.push(await serve(work, "BASE", vars, args));
      env.BASE = servers[0].base;
      for (const [name, { withoutVars = [], withoutConfig = [] }] of Object.entries(
        suite.more ?? {},
      )) {
        const left = Object.entries(vars).filter(([k]) => !withoutVars.includes(k));
        const config = join(work, `${name}.toml`);
        if (withoutConfig.length) lesserConfig(config, withoutConfig);
        const extra = withoutConfig.length ? ["--config", config] : args;
        const server = await serve(work, name, Object.fromEntries(left), extra);
        servers.push(server);
        env[name] = server.base;
      }
    }

    const child = start(process.execPath, [join(HERE, file)], ["ignore", "pipe", "pipe"], env);
    for (const stream of [child.stdout, child.stderr]) {
      stream.setEncoding("utf8");
      stream.on("data", say);
    }
    const minutes = suite.minutes ?? 10;
    let late = false;
    const timer = setTimeout(() => {
      late = true;
      signal(child, "SIGKILL");
    }, minutes * 60_000);
    const how = await child.ended;
    clearTimeout(timer);
    const count = (word) => text.match(new RegExp(`^${word}\\b`, "gm"))?.length ?? 0;
    let line = `${count("PASS")} passed, ${count("FAIL")} failed, ${count("SKIP")} skipped`;
    if (late) line += `, stopped after ${minutes} minutes`;
    else if (how !== 0) line += `, exit ${how}`;
    if (how !== 0)
      for (const { log } of servers)
        say(`--- ${log}\n${readFileSync(log, "utf8").split("\n").slice(-60).join("\n")}\n`);
    return { file, passed: how === 0, line };
  } catch (e) {
    say(`${e.message}\n`);
    return { file, passed: false, line: "did not run" };
  } finally {
    for (const { child } of servers) await stop(child);
    rmSync(work, { recursive: true, force: true, maxRetries: 5 });
    if (jobs > 1) process.stdout.write(text);
  }
};

const results = [];
const waiting = asked.length ? [...new Set(asked)] : files.sort();
await Promise.all(
  Array.from({ length: jobs }, async () => {
    while (waiting.length) results.push(await run(waiting.shift()));
  }),
);
console.log("");
for (const { file, passed, line } of results) console.log(passed ? "ok  " : "FAIL", file, line);
process.exit(results.every((r) => r.passed) ? 0 : 1);
