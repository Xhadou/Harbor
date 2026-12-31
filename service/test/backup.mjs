// Tests for the database backup (scripts/backup.mjs, restore.mjs, backup-schedule.sh). Local only:
// a real local D1 is backed up and restored with Wrangler, and a stand-in for Wrangler plays the
// failures. Nothing reaches Cloudflare, launchd or the real backup folder.
//
//   node test/backup.mjs
import { spawn, spawnSync } from "node:child_process";
import {
  chmodSync,
  copyFileSync,
  cpSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  realpathSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  backupName,
  backupTime,
  checkTables,
  expired,
  KEEP,
  loadDump,
  importStatements,
  readBackup,
  schemaTables,
  SERVICE,
  SKIP,
} from "../scripts/backup-lib.mjs";
import { DatabaseSync } from "node:sqlite";

let failed = 0;
const ok = (name, cond, got) => {
  if (!cond) failed += 1;
  console.log(cond ? "PASS" : "FAIL", name, cond ? "" : (JSON.stringify(got) ?? ""));
};
const throws = (run) => {
  try {
    run();
    return "";
  } catch (e) {
    return e.message;
  }
};

const T = realpathSync(mkdtempSync(join(tmpdir(), "harbor-backup-test-")));
const HOME = join(T, "home");
mkdirSync(HOME);
const DAY = 24 * 60 * 60 * 1000;
const mode = (path) => (statSync(path).mode & 0o777).toString(8);
const env = (extra) => ({
  PATH: process.env.PATH,
  HOME,
  HARBOR_BACKUP_RETRY_WAITS: "0,0",
  ...extra,
});
const node = (script, args, extra) => {
  const r = spawnSync(process.execPath, [join(SERVICE, "scripts", script), ...args], {
    env: env(extra),
    encoding: "utf8",
  });
  return { code: r.status, out: r.stdout + r.stderr };
};
const real = (...args) => {
  const r = spawnSync(
    process.execPath,
    [
      join(SERVICE, "node_modules/wrangler/bin/wrangler.js"),
      ...args,
      ...(args.includes("--config") ? [] : ["--config", CONFIG]),
    ],
    { cwd: T, env: { ...env(), WRANGLER_SEND_METRICS: "false" }, encoding: "utf8" },
  );
  if (r.status !== 0) throw new Error(r.stderr + r.stdout);
};
const sqliteIn = (dir) => {
  const at = join(dir, "v3/d1/miniflare-D1DatabaseObject");
  return join(
    at,
    readdirSync(at).find((f) => f.endsWith(".sqlite") && !f.startsWith("metadata")),
  );
};
const rowsOf = (db, table) =>
  db
    .prepare(`SELECT * FROM "${table}"`)
    .all()
    .map((r) => JSON.stringify(r))
    .sort();

/** The rows a restore puts back as they were: all but the documents' revisions (scripts/new-revisions.sql). */
const asCopied = (db, table) =>
  table === "docs"
    ? db
        .prepare("SELECT account, key, at, value FROM docs ORDER BY account, key")
        .all()
        .map((r) => JSON.stringify(r))
    : rowsOf(db, table);

const MARK = "com.apple.metadata:com_apple_backup_excludeItem";
const marked = (dir) => spawnSync("/usr/bin/xattr", ["-p", MARK, dir]).status === 0;
/** A private folder that already has Time Machine's mark, which tmutil needs ten seconds to set. */
const folder = (dir) => {
  mkdirSync(dir, { recursive: true, mode: 0o700 });
  if (process.platform === "darwin") spawnSync("/usr/bin/xattr", ["-w", MARK, "x", dir]);
  return dir;
};

// ---- Names, pruning, table lists ----

{
  const now = Date.UTC(2026, 11, 30, 5, 15);
  const daily = Array.from({ length: 120 }, (_, i) => backupName(new Date(now - i * DAY)));
  const gone = new Set(expired(daily, now));
  const left = daily.filter((n) => !gone.has(n));
  ok(
    "keeps the last 14 days",
    daily.slice(0, 14).every((n) => !gone.has(n)),
  );
  ok("keeps about 20 of 120", left.length >= 19 && left.length <= 21, left.length);
  ok(
    "nothing over 8 weeks stays",
    left.every((n) => now - backupTime(n) < 56 * DAY),
    left,
  );
  // Day by day, as it really runs: what is kept must not depend on seeing every file at once.
  let kept = [];
  let oldest = 0;
  for (let i = 119; i >= 0; i -= 1) {
    const at = now - i * DAY;
    kept.push(backupName(new Date(at)));
    const old = expired(kept, at);
    kept = kept.filter((n) => !old.includes(n));
    oldest = Math.max(oldest, at - Math.min(...kept.map(backupTime)));
  }
  ok("the same when pruned daily", kept.sort().join() === left.sort().join(), kept);
  ok("daily runs still reach back 7 weeks", oldest >= 49 * DAY && oldest < 56 * DAY, oldest / DAY);
  const two = [backupName(new Date(now)), backupName(new Date(now - 3600_000))];
  ok("the older of one day goes", expired(two, now).join() === two[1]);
  ok("the newest stays however old", expired([daily[119]], now).length === 0);
  const foreign = [
    "harbor-service-20250101T000000Z.sql.gz.bak",
    "harbor-service-20250101T000000Z.sql",
    "harbor-service-20251341T000000Z.sql.gz",
    "xharbor-service-20250101T000000Z.sql.gz",
    "harbor-service-latest.sql.gz",
  ];
  ok("other names are never ours", expired([...foreign, ...two], now).join() === two[1]);
}
const SCHEMA = readFileSync(join(SERVICE, "schema.sql"), "utf8");
ok("schema.sql is covered", throws(() => checkTables(schemaTables(SCHEMA), "schema.sql")) === "");
ok(
  "every CREATE TABLE is seen",
  schemaTables(SCHEMA).length === SCHEMA.match(/create table/gi).length,
);
ok(
  "a new table in schema.sql is refused",
  throws(() =>
    checkTables(schemaTables(`${SCHEMA}\nCREATE TABLE gifts (id TEXT);`), "schema.sql"),
  ).includes("gifts"),
);

// ---- A real local D1 ----

const CONFIG = join(T, "wrangler.toml");
writeFileSync(
  CONFIG,
  'name = "t"\ncompatibility_date = "2026-11-01"\n[[d1_databases]]\nbinding = "DB"\n' +
    'database_name = "harbor-service"\ndatabase_id = "00000000-0000-0000-0000-000000000001"\n',
);
/** What restore.mjs --local fills: the service's own config, so wrangler dev can open it. */
const PROD_CONFIG = join(SERVICE, "wrangler.toml");
const STATE = join(T, ".wrangler/state");
real(
  "d1",
  "execute",
  "harbor-service",
  "--local",
  "--persist-to",
  STATE,
  "--file",
  join(SERVICE, "schema.sql"),
);
// As in the live database, Wrangler's own list of migrations is there too.
cpSync(join(SERVICE, "migrations"), join(T, "migrations"), { recursive: true });
real("d1", "migrations", "apply", "harbor-service", "--local", "--persist-to", STATE);
const SOURCE = sqliteIn(STATE);
const NASTY = `it's "quoted"; -- not a comment /* nor this */ 'x''y'\nline two\r\nthree\ttab \\ 🎬👩‍👩‍👧 日本語 %s <<10:0>> ');DROP TABLE users;`;
const secret = "SECRET-MARKER";
{
  const db = new DatabaseSync(SOURCE);
  const put = (table, row) =>
    db
      .prepare(
        `INSERT INTO ${table} (${Object.keys(row).join()}) VALUES (${Object.keys(row).map(() => "?")})`,
      )
      .run(...Object.values(row));
  for (let i = 0; i < 12; i += 1) {
    const id = `u${i}`;
    put("users", {
      id,
      username: i ? `name${i}` : "o'brien 🎬",
      username_key: `name${i}`,
      salt: "s",
      hash: secret,
      iterations: 100000,
      recovery: "r",
      created: "2026-01-01T00:00:00.000Z",
    });
    put("docs", { account: id, key: "account:roster", rev: i, at: "2026", value: `{"n":${i}}` });
    put("sessions", { sid: `s${i}`, account: id, hash: secret, expires: 1 });
  }
  const long = JSON.stringify(`${NASTY}🎬'`.repeat(2000)).slice(0, 95_900);
  put("docs", { account: "u0", key: "p:library", rev: 9007199254740991, at: "2026", value: long });
  put("docs", { account: "u1", key: "p:library", rev: 1, at: "2026", value: "'".repeat(96_000) });
  put("docs", { account: "it's", key: "a;b\nc", rev: -1, at: "", value: "\n".repeat(30_000) });
  // A profile picture at its limit: 128 KB, stored as base64.
  put("profiles", { account: "u0", description: NASTY, avatar: "A_-b".repeat(43_691) });
  put("profiles", { account: "u1", alias: null, location: "" });
  put("activity", {
    account: "u0",
    key: "k",
    kind: "movie",
    meta_id: "tt1",
    title: NASTY,
    rating: 7.123456789012345,
    at: 1798600000000,
  });
  put("activity", {
    account: "u0",
    key: "l",
    kind: "m",
    meta_id: "t",
    title: "",
    rating: 8,
    at: 0,
  });
  put("friends", { id: "f", a: "u0", b: "u1", status: "friends", at: 1 });
  put("notifications", { id: "n", account: "u0", type: "t", title: NASTY, at: 1 });
  put("shares", { id: "x", sender: "u0", recipient: "u1", source_id: "c", body: NASTY, at: 1 });
  put("reports", { id: 41, kind: "bug", at: "2026", body: NASTY });
  // The newest report is gone, but its id has been used.
  put("reports", { id: 57, kind: "bug", at: "2026", body: "" });
  db.exec("DELETE FROM reports WHERE id = 57");
  put("moderation", { account: "u5", note: NASTY, at: 1 });
  put("blocked_terms", { term: "naïve" });
  for (const table of ["imdb_shards", "rank_lists"]) put(table, { key: "k", body: "big" });
  put("simkl_ratings", { spec: "k", at: 1 });
  put("attempts", { key: "k", n: 1, until: 1 });
  db.close();
}

const OUT = folder(join(T, "copies with space"));
const withReal = { HARBOR_BACKUP_CONFIG: CONFIG, HARBOR_BACKUP_DIR: OUT };
const first = node("backup.mjs", ["--local"], withReal);
const files = existsSync(OUT) ? readdirSync(OUT) : [];
ok("backs up a local D1", first.code === 0 && files.length === 1, first.out);
ok(
  "nothing else is left in the folder",
  files.every((f) => backupTime(f) !== null),
  files,
);
ok("the file is private", mode(join(OUT, files[0])) === "600");
ok("the log holds no data", !first.out.includes(secret) && !first.out.includes("brien"), first.out);

const COPY = join(OUT, files[0]);
const source = new DatabaseSync(SOURCE);
{
  const { sql } = readBackup(COPY);
  const db = loadDump(sql);
  ok(
    "the copy has every kept row, exactly",
    KEEP.every((t) => rowsOf(db, t).join() === rowsOf(source, t).join()),
    KEEP.filter((t) => rowsOf(db, t).join() !== rowsOf(source, t).join()),
  );
  ok(
    "skipped tables are there, empty",
    Object.keys(SKIP).every((t) => rowsOf(db, t).length === 0),
  );
  const tables = (d) =>
    d
      .prepare("SELECT name FROM sqlite_schema WHERE type = 'table'")
      .all()
      .map((r) => r.name);
  ok("the source has d1_migrations, as the live one", tables(source).includes("d1_migrations"));
  ok("its rows are not copied", rowsOf(db, "d1_migrations").length === 0);
  const statements = [...importStatements(db)];
  ok("nor is it restored", !statements.some((s) => s.includes("d1_migrations")));
  db.exec("DELETE FROM reports");
  const empty = loadDump([...importStatements(db)].join("\n"));
  empty.exec("INSERT INTO reports (kind, at, body) VALUES ('bug', '', '')");
  ok(
    "ids go on even when every report was deleted",
    empty.prepare("SELECT max(id) AS id FROM reports").get().id === 58,
  );
  ok(
    "every statement fits D1's 100,000 bytes",
    statements.every((s) => Buffer.byteLength(s) < 100_000),
  );
  ok(
    "the plain export would not have fitted",
    sql.split("\n").some((l) => Buffer.byteLength(l) > 100_000),
  );
}

const BACK = join(T, "restored");
const restored = node("restore.mjs", [COPY, "--local", BACK]);
ok("restores into a new local D1", restored.code === 0, restored.out);
if (restored.code === 0) {
  const db = new DatabaseSync(sqliteIn(BACK));
  const day = Date.now() - 86_400_000;
  ok("no document has its old revision", !db.prepare("SELECT 1 FROM docs WHERE rev < ?").get(day));
  for (const t of KEEP)
    ok(`${t}: every row is the same`, asCopied(db, t).join() === asCopied(source, t).join());
  const shape = (d) =>
    d
      .prepare(
        "SELECT type, name, sql FROM sqlite_schema WHERE name NOT GLOB '_cf_*' AND name NOT GLOB 'sqlite_*' AND name != 'd1_migrations' ORDER BY type, name",
      )
      .all();
  ok("same tables and indexes", JSON.stringify(shape(db)) === JSON.stringify(shape(source)));
  db.close();
  // Through D1 itself, as the service would.
  real(
    "d1",
    "execute",
    "harbor-service",
    "--local",
    "--persist-to",
    BACK,
    "--config",
    PROD_CONFIG,
    "--command",
    "INSERT INTO reports (kind, at, body) VALUES ('bug', '', 'new')",
  );
  const after = new DatabaseSync(sqliteIn(BACK));
  const { id } = after.prepare("SELECT id FROM reports WHERE body = 'new'").get();
  ok("a new report does not get a deleted one's id", id === 58, id);
  after.close();
  const again = node("restore.mjs", [COPY, "--local", BACK]);
  ok("refuses a target that has tables", again.code === 1 && /already has/.test(again.out), again);
}

// ---- A stand-in for Wrangler ----

const EXPORTS = join(T, "exports");
mkdirSync(EXPORTS);
const tables = KEEP.flatMap((t) => ["--table", t]);
real("d1", "export", "harbor-service", "--local", "--output", join(EXPORTS, "schema"), "--no-data");
real(
  "d1",
  "export",
  "harbor-service",
  "--local",
  "--output",
  join(EXPORTS, "data"),
  "--no-schema",
  ...tables,
);
source.close();
const FAKE = join(T, "fake.mjs");
writeFileSync(
  FAKE,
  `import { appendFileSync, existsSync, readFileSync, writeFileSync } from "node:fs";
import { DatabaseSync } from "node:sqlite";
const a = process.argv.slice(2);
const { FAKE_MODE: mode, FAKE_DB: file, FAKE_CALLS: calls } = process.env;
const n = existsSync(calls) ? readFileSync(calls, "utf8").split("\\n").length : 0;
appendFileSync(calls, (n ? "\\n" : "") + JSON.stringify(a));
if (mode === "fail" || (mode === "flaky" && n === 0)) {
  console.error("\\x1b[31mX [ERROR] no network https://signed.example/?token=${secret}\\x1b[0m\\n");
  process.exit(1);
}
const after = (flag) => a[a.indexOf(flag) + 1];
if (a[1] === "info") console.log(JSON.stringify({ uuid: process.env.FAKE_UUID }));
else if (a[1] === "execute" && a.includes("--file")) {
  const db = new DatabaseSync(file);
  db.exec(readFileSync(after("--file"), "utf8"));
} else if (a[1] === "execute") {
  const db = new DatabaseSync(file);
  console.log(JSON.stringify([{ results: db.prepare(after("--command")).all(), success: true }]));
} else if (a[1] === "export") {
  const part = a.includes("--no-data") ? "schema" : "data";
  let sql = readFileSync(${JSON.stringify(EXPORTS)} + "/" + part, "utf8");
  if (mode === "users0" && part === "data")
    sql = sql.split("\\n").filter((l) => !l.startsWith('INSERT INTO "users"')).join("\\n");
  if (mode === "few" && part === "data")
    sql = sql.split("\\n").filter((l) => !/^INSERT INTO "users".*'u([4-9]|1.)'/.test(l)).join("\\n");
  if (mode === "cut" && part === "data") sql = sql.slice(0, sql.indexOf("${secret}") + 3);
  if (mode === "cut-between" && part === "data") sql = sql.split("\\n").slice(0, -2).join("\\n");
  if (mode === "cut-schema" && part === "schema") sql = sql.split("\\n").slice(0, -2).join("\\n");
  if (mode === "cut-end") sql = sql.trimEnd().slice(0, part === "data" ? -4 : undefined);
  writeFileSync(after("--output"), sql);
}
`,
);
const variant = (name, sql) => {
  const file = join(T, `${name}.sqlite`);
  copyFileSync(SOURCE, file);
  const db = new DatabaseSync(file);
  db.exec(sql);
  db.close();
  return file;
};
const FULL = variant("full", "SELECT 1");
// A folder the script makes itself; it waits for tmutil, so it runs beside the rest.
const NEW = join(T, "made", "by the script");
const making = spawn(process.execPath, [join(SERVICE, "scripts/backup.mjs")], {
  env: env({
    HARBOR_BACKUP_CONFIG: CONFIG,
    HARBOR_BACKUP_DIR: NEW,
    HARBOR_BACKUP_WRANGLER: FAKE,
    FAKE_DB: FULL,
    FAKE_CALLS: join(T, "calls-new"),
  }),
  stdio: "ignore",
});
const made = new Promise((done) => making.on("exit", done));
let round = 0;
/** One backup with the stand-in, in a folder that already holds an old copy and strangers' files. */
const play = (fakeMode, { args = ["--scheduled"], db = FULL, seed = [], extra = {} } = {}) => {
  round += 1;
  const dir = folder(join(T, `play-${round}`));
  for (const name of seed) copyFileSync(COPY, join(dir, name));
  const calls = join(T, `calls-${round}`);
  const told = join(T, `told-${round}`);
  const said = join(T, "osascript");
  writeFileSync(said, '#!/bin/sh\necho "$@" >> "$FAKE_TOLD"\n', { mode: 0o755 });
  const vars = {
    HARBOR_BACKUP_CONFIG: CONFIG,
    HARBOR_BACKUP_DIR: dir,
    HARBOR_BACKUP_WRANGLER: FAKE,
    HARBOR_BACKUP_OSASCRIPT: said,
    FAKE_MODE: fakeMode,
    FAKE_DB: db,
    FAKE_CALLS: calls,
    FAKE_TOLD: told,
    ...extra,
  };
  const r = node("backup.mjs", args, vars);
  const read = (file) => (existsSync(file) ? readFileSync(file, "utf8") : "");
  return {
    ...r,
    dir,
    vars,
    left: readdirSync(dir).sort(),
    told: read(told),
    calls: read(calls)
      .split("\n")
      .filter(Boolean)
      .map((l) => JSON.parse(l)),
  };
};
const ago = (days) => backupName(new Date(Date.now() - days * DAY));
const OLD = [ago(100), ago(70), ago(3)].sort();
/** Failed, told the person, saved nothing, deleted nothing, showed nothing of the data. */
const refused = (name, r, words, tries) => {
  ok(
    name,
    r.code === 1 &&
      words.test(r.out) &&
      words.test(r.told) &&
      r.left.join() === OLD.join() &&
      !(r.out + r.told).includes(secret.slice(0, 3)) &&
      (tries === undefined || r.out.split("trying again").length - 1 === tries),
    { code: r.code, out: r.out, told: r.told, left: r.left },
  );
};

const STRANGERS = [
  "harbor-service-20250101T000000Z.sql.gz.bak",
  "harbor-service-notes.sql.gz",
  "photo.jpg",
];
const good = play("ok", { seed: [...OLD, ...STRANGERS] });
ok("a good run exits 0 and is quiet", good.code === 0 && good.told === "", good.out);
ok(
  "old copies go only after a good one, strangers stay",
  !good.left.includes(OLD[0]) &&
    !good.left.includes(OLD[1]) &&
    good.left.includes(OLD[2]) &&
    STRANGERS.every((n) => good.left.includes(n)) &&
    good.left.length === 5,
  good.left,
);
ok(
  "every call is remote, exports never ask",
  good.calls.every((c) => c.includes("--remote") && !c.includes("--local")) &&
    good.calls.filter((c) => c[1] === "export").every((c) => c.includes("-y")),
);
ok(
  "only exports and SELECTs reach the database",
  good.calls.every(
    (c) =>
      c[1] === "export" ||
      (c[1] === "execute" && c[c.indexOf("--command") + 1].startsWith("SELECT ")),
  ),
);
const recent = play("ok", { seed: [ago(0.2)] });
ok("a scheduled run skips when a copy is recent", recent.code === 0 && recent.calls.length === 0);
const flaky = play("flaky", { seed: OLD });
ok("a scheduled run tries again", flaky.code === 0 && /trying again/.test(flaky.out), flaky.out);

refused("wrangler failing", play("fail", { seed: OLD }), /no network <link>/, 2);
refused("export cut inside a row", play("cut", { seed: OLD }), /cut short/, 2);
refused("export cut near its end", play("cut-end", { seed: OLD }), /cut short/, 2);
refused("export cut between rows", play("cut-between", { seed: OLD }), /every row of/, 2);
refused("export without an index", play("cut-schema", { seed: OLD }), /structure/, 2);
refused(
  "empty users",
  play("users0", { seed: OLD, db: variant("users0", "DELETE FROM users") }),
  /too few rows in users/,
  0,
);
refused(
  "a table nobody listed",
  play("ok", { seed: OLD, db: variant("extra", "CREATE TABLE gifts (id TEXT)") }),
  /gifts/,
  0,
);
refused(
  "a kept table missing",
  play("ok", { seed: OLD, db: variant("less", "DROP TABLE friends") }),
  /lacks .*friends/,
  0,
);
const few = play("few", {
  seed: OLD,
  db: variant("few", "DELETE FROM users WHERE id GLOB 'u[4-9]' OR id GLOB 'u1?'"),
});
ok(
  "most users gone: saved and told, nothing deleted",
  few.code === 1 &&
    /less than half/.test(few.told) &&
    few.left.length === 4 &&
    OLD.every((n) => few.left.includes(n)),
  { out: few.out, left: few.left },
);
const byHand = play("fail", { args: [] });
ok(
  "by hand: one try, no notification",
  byHand.code === 1 && byHand.told === "" && byHand.calls.length === 1,
);

// ---- The folder ----

{
  const dead = folder(join(T, "dead"));
  mkdirSync(join(dead, ".harbor-work-999999-abcDEF"), { recursive: true, mode: 0o700 });
  mkdirSync(join(dead, `.harbor-work-${process.pid}-abcDEF`), { mode: 0o700 });
  const r = play("ok", { args: [], extra: { HARBOR_BACKUP_DIR: dead } });
  const names = readdirSync(dead).filter((n) => n.startsWith("."));
  ok(
    "a killed run's leftovers go, a running one's stay",
    r.code === 0 && names.join() === `.harbor-work-${process.pid}-abcDEF`,
    names,
  );
  chmodSync(dead, 0o755);
  const open = play("ok", { args: [], extra: { HARBOR_BACKUP_DIR: dead } });
  ok("refuses a folder others can open", open.code === 1 && /chmod 700/.test(open.out), open.out);
  const repo = join(T, "repo");
  mkdirSync(join(repo, ".git"), { recursive: true });
  const inside = join(repo, "a", "b");
  const r2 = play("ok", { args: [], extra: { HARBOR_BACKUP_DIR: inside } });
  ok(
    "refuses a folder in a git repository",
    r2.code === 1 && /git repository/.test(r2.out) && !existsSync(join(repo, "a")),
    r2.out,
  );
  const bare = node("backup.mjs", ["--local"], { HARBOR_BACKUP_CONFIG: CONFIG });
  ok("--local needs its own folder", bare.code === 1 && /HARBOR_BACKUP_DIR/.test(bare.out));
}

// ---- Restoring to Cloudflare (stand-in only) ----

const PROD = /database_id = "([^"]+)"/.exec(
  readFileSync(join(SERVICE, "wrangler.toml"), "utf8"),
)[1];
{
  const calls = join(T, "calls-restore");
  const target = join(T, "target.sqlite");
  const vars = {
    HARBOR_BACKUP_WRANGLER: FAKE,
    FAKE_CALLS: calls,
    FAKE_DB: target,
    FAKE_UUID: "new",
  };
  for (const name of ["harbor-service", "Harbor-Service", " harbor-service ", "DB", PROD]) {
    const r = node("restore.mjs", [COPY, "--database", name], vars);
    ok(
      `restore refuses ${JSON.stringify(name === PROD ? "the production id" : name)}`,
      r.code === 1 && /production/.test(r.out) && !existsSync(calls),
      r.out,
    );
  }
  const alias = node("restore.mjs", [COPY, "--database", "other"], { ...vars, FAKE_UUID: PROD });
  ok("restore refuses production's id under another name", /production/.test(alias.out), alias.out);
  const fresh = node("restore.mjs", [COPY, "--database", "harbor-service-2"], vars);
  ok("restore fills a new named database", fresh.code === 0, fresh.out);
  const a = new DatabaseSync(target);
  const b = new DatabaseSync(SOURCE);
  ok(
    "with every row the same",
    KEEP.every((t) => asCopied(a, t).join() === asCopied(b, t).join()),
  );
  const none = node("restore.mjs", [COPY]);
  ok("restore needs a target", none.code === 1 && /usage/.test(none.out));
  const bad = join(T, "cut.sql.gz");
  writeFileSync(bad, readFileSync(COPY).subarray(0, 500));
  const r = node("restore.mjs", [bad, "--local", join(T, "never")]);
  ok("restore refuses a damaged file", r.code === 1 && /cannot be read/.test(r.out), r.out);
}

// ---- The launchd job, rendered but never loaded ----

if (process.platform === "darwin") {
  const plist = join(T, "job.plist");
  const dir = folder(join(T, `it's <&> "here"`));
  const sh = spawnSync(
    "/bin/bash",
    [join(SERVICE, "scripts/backup-schedule.sh"), "render", plist],
    {
      env: env({ HARBOR_BACKUP_DIR: dir }),
      encoding: "utf8",
    },
  );
  ok("the plist renders", sh.status === 0, sh.stderr);
  const job = JSON.parse(
    spawnSync("plutil", ["-convert", "json", "-o", "-", plist], { encoding: "utf8" }).stdout,
  );
  ok(
    "daily, at login, private log",
    job.StartCalendarInterval.Hour === 5 && job.RunAtLoad && job.Umask === 0o077,
  );
  const base = play("ok");
  const run = (args) =>
    spawnSync(args[0], args.slice(1), {
      cwd: "/",
      env: { ...base.vars, HOME, ...job.EnvironmentVariables },
      encoding: "utf8",
    });
  const r = run(job.ProgramArguments);
  ok(
    "runs with launchd's bare environment",
    r.status === 0 && readdirSync(dir).filter((n) => backupTime(n)).length === 1,
    r.stdout + r.stderr,
  );
  const gone = run(job.ProgramArguments.with(4, "/nowhere/node"));
  ok(
    "tells when Node is gone",
    gone.status === 1 && /not where it was/.test(readFileSync(base.vars.FAKE_TOLD, "utf8")),
    gone.stdout,
  );
}

const code = await made;
ok("makes its folder, private", code === 0 && mode(NEW) === "700", code);
ok("and keeps it out of Time Machine", process.platform !== "darwin" || marked(NEW));

if (failed) console.log(`kept for a look: ${T}`);
else rmSync(T, { recursive: true, force: true });
console.log(failed ? `${failed} failed` : "all passed");
process.exitCode = failed ? 1 : 0;
