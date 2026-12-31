// Shared by backup.mjs and restore.mjs: which tables are kept, how a dump is checked, and how rows
// become SQL that D1 accepts again.
import { spawnSync } from "node:child_process";
import { existsSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { gunzipSync } from "node:zlib";

// node:sqlite works without a flag but still says it is experimental on every run.
const emitWarning = process.emitWarning;
process.emitWarning = (warning, ...rest) => {
  if (!String(warning?.message ?? warning).includes("SQLite")) emitWarning(warning, ...rest);
};
const { DatabaseSync } = await import("node:sqlite");

export const SERVICE = join(dirname(fileURLToPath(import.meta.url)), "..");
export const SCHEMA = join(SERVICE, "schema.sql");
export const PRODUCTION = "harbor-service";

/** Tables whose rows are backed up. A new table goes here or in SKIP; the backup fails until it does. */
export const KEEP = [
  "users",
  "docs",
  "profiles",
  "activity",
  "friends",
  "notifications",
  "shares",
  "reports",
  "moderation",
  "blocked_terms",
];

/** Tables whose rows are left out, and why. Their empty structure is kept. */
export const SKIP = {
  imdb_shards: "rebuilt by refresh-imdb.mjs",
  rank_lists: "rebuilt by refresh-rankings.mjs and refresh-titles.mjs",
  simkl_ratings: "a cache, filled again as titles are looked up",
  attempts: "rate-limit counters",
  handovers: "gone after ten minutes",
  changes:
    "a mark per account, made anew by the next write; without one a device is sent everything",
  // The secret in a session changes at every renewal, so most rows would already be refused after a
  // restore, and the rest would bring back devices that were signed out since. Signing in again is
  // all it costs, and the copies then say nothing about people's devices.
  sessions: "stale within the hour; people sign in again after a restore",
};

/** Fewer rows than this means the copy is not one worth keeping. */
export const MINIMUM = { users: 1, docs: 1 };

/** A failure worded by us, safe to log: no rows, no addresses. `retry` marks one that may pass. */
export class Fault extends Error {
  constructor(message, { retry = false } = {}) {
    super(message);
    this.retry = retry;
  }
}

export function schemaTables(sql) {
  return [
    ...sql.matchAll(/^\s*CREATE\s+TABLE\s+(?:IF\s+NOT\s+EXISTS\s+)?["'`[]?([A-Za-z0-9_]+)/gim),
  ].map((m) => m[1]);
}

export function checkTables(names, where) {
  const unknown = names.filter((name) => !KEEP.includes(name) && !Object.hasOwn(SKIP, name));
  if (unknown.length)
    throw new Fault(
      `${where} has a table the backup does not know: ${unknown.join(", ")}. Add it to KEEP or SKIP in service/scripts/backup-lib.mjs`,
    );
  const missing = KEEP.filter((name) => !names.includes(name));
  if (missing.length) throw new Fault(`${where} lacks a table to back up: ${missing.join(", ")}`);
}

export function checkMinimum(counts) {
  for (const [table, least] of Object.entries(MINIMUM))
    if (!(counts[table] >= least)) throw new Fault(`the copy has too few rows in ${table}`);
}

const q = (name) => `"${name.replaceAll('"', '""')}"`;
export const OBJECTS_SQL =
  "SELECT type, name FROM sqlite_schema WHERE sql IS NOT NULL ORDER BY type, name";
export const COUNTS_SQL = `SELECT ${KEEP.map((t) => `(SELECT count(*) FROM ${q(t)}) AS ${q(t)}`).join(", ")}`;
/** Rows of OBJECTS_SQL without SQLite's, D1's and Wrangler's own: `d1_migrations` is Wrangler's list
 * of applied migrations. A restored database does without it; schema and migrations agree there,
 * and each migration is safe to run again. */
export const ownObjects = (rows) =>
  rows.filter((r) => !/^(sqlite_|_cf_)/.test(r.name) && r.name !== "d1_migrations");

/** The last id each AUTOINCREMENT table gave out, as JSON. An export of chosen tables leaves it out,
 * and an id whose row was deleted would be given to a new row after a restore. */
export const SEQUENCES_SQL =
  "SELECT json_group_object(name, seq) AS sequences FROM sqlite_sequence WHERE name != 'd1_migrations'";
export const sequencesOf = (rows) => JSON.parse(rows[0].sequences);
export const sequenceStatements = (sequences) =>
  Object.entries(sequences).flatMap(([name, seq]) => [
    `DELETE FROM sqlite_sequence WHERE name=${literal(name)};`,
    `INSERT INTO sqlite_sequence (name, seq) VALUES(${literal(name)},${seq});`,
  ]);

/** Runs a dump into an empty database in memory, so nothing readable is left on the disk. */
export function loadDump(sql) {
  const db = new DatabaseSync(":memory:");
  try {
    db.exec(sql);
  } catch {
    // SQLite's own message can quote the text it stopped at, which is someone's data.
    throw new Fault("the export is not complete SQL; it was probably cut short", { retry: true });
  }
  const health = db.prepare("PRAGMA integrity_check").all();
  if (health.length !== 1 || health[0].integrity_check !== "ok")
    throw new Fault("the export loads but fails SQLite's integrity check");
  return db;
}

export const countRows = (db) => ({ ...db.prepare(COUNTS_SQL).get() });

// ---- The backup file: gzip of one line about it, then SQL ----

const HEAD = "-- harbor-service backup ";
export const packText = (about, sql) => `${HEAD}${JSON.stringify(about)}\n${sql}`;

export function readBackup(file) {
  let text;
  try {
    text = gunzipSync(readFileSync(file)).toString("utf8");
  } catch (e) {
    throw new Fault(`the backup cannot be read (${e.code ?? "not gzip"})`);
  }
  if (!text.startsWith(HEAD)) throw new Fault("this file was not made by backup.mjs");
  return { about: JSON.parse(text.slice(HEAD.length, text.indexOf("\n"))), sql: text };
}

// ---- Which copies stay ----

export const DAILY = 14;
export const WEEKLY = 8;
const DAY = 24 * 60 * 60 * 1000;
const NAME = /^harbor-service-(\d{4})(\d\d)(\d\d)T(\d\d)(\d\d)(\d\d)Z\.sql\.gz$/;

export const backupName = (at) =>
  `harbor-service-${at.toISOString().slice(0, 19).replace(/[-:]/g, "")}Z.sql.gz`;

/** When a file was made, from its name; null for anything not named exactly as we name ours. */
export function backupTime(name) {
  const m = NAME.exec(name);
  if (!m) return null;
  const at = new Date(Date.UTC(+m[1], +m[2] - 1, +m[3], +m[4], +m[5], +m[6]));
  return backupName(at) === name ? at.getTime() : null;
}

/** The newest of each of the last 14 days and of each week up to 8 weeks back; the rest can go. */
export function expired(names, now) {
  const seen = new Set();
  return names
    .map((name) => ({ name, at: backupTime(name) }))
    .filter((f) => f.at !== null)
    .sort((a, b) => b.at - a.at)
    .filter(({ at }, i) => {
      const age = now - at;
      const day = `d${Math.floor(at / DAY)}`;
      const week = `w${Math.floor(at / (7 * DAY))}`;
      const keep =
        i === 0 ||
        (age < DAILY * DAY && !seen.has(day)) ||
        (age < WEEKLY * 7 * DAY && !seen.has(week));
      seen.add(day).add(week);
      return !keep;
    })
    .map((f) => f.name);
}

// ---- Rows as SQL that D1 takes ----

// D1 refuses a statement over 100,000 bytes, and its own export writes one INSERT per row whatever
// the size: a 96 KB document or a profile picture comes out too long to be put back as it is.
const STATEMENT = 90_000;
const bytes = (text) => Buffer.byteLength(text);

// Line breaks are spelled as char(), the way D1's own export does it. The export marks them with a
// plain \n, so a \n that someone typed in a text with a real line break becomes one too; the marks
// here are never part of the text.
function textLiteral(text) {
  let out = text.replaceAll("'", "''");
  const wraps = [];
  for (const code of [10, 13, 0]) {
    const char = String.fromCharCode(code);
    if (!text.includes(char)) continue;
    let n = 0;
    while (text.includes(`<<${code}:${n}>>`)) n += 1;
    out = out.replaceAll(char, `<<${code}:${n}>>`);
    wraps.push([`<<${code}:${n}>>`, code]);
  }
  return wraps.reduce((sql, [mark, code]) => `replace(${sql},'${mark}',char(${code}))`, `'${out}'`);
}

function literal(value) {
  if (value === null) return "NULL";
  if (typeof value === "bigint") return String(value);
  if (typeof value === "number") {
    if (!Number.isFinite(value)) return value > 0 ? "9e999" : "-9e999";
    return Number.isInteger(value) ? value.toFixed(1) : String(value);
  }
  if (typeof value === "string") return textLiteral(value);
  return `X'${Buffer.from(value).toString("hex")}'`;
}

function* pieces(text) {
  for (let from = 0; from < text.length;) {
    let to = Math.min(text.length, from + 40_000);
    while (bytes(textLiteral(text.slice(from, to))) > STATEMENT - 5_000)
      to = from + Math.floor((to - from) / 2);
    // Not between the two halves of an emoji.
    if (to < text.length && /[\uD800-\uDBFF]/.test(text[to - 1])) to -= 1;
    yield textLiteral(text.slice(from, to));
    from = to;
  }
}

function* rowStatements(table, columns, row) {
  const values = columns.map((c) => literal(row[c.name]));
  const insert = () =>
    `INSERT INTO ${q(table)} (${columns.map((c) => q(c.name)).join(",")}) VALUES(${values.join(",")});`;
  const later = [];
  while (bytes(insert()) > STATEMENT) {
    let longest = -1;
    columns.forEach((c, i) => {
      if (c.pk || typeof row[c.name] !== "string" || later.includes(i)) return;
      if (longest < 0 || values[i].length > values[longest].length) longest = i;
    });
    if (longest < 0) throw new Fault(`a row in ${table} is too large to be restored to D1`);
    values[longest] = "''";
    later.push(longest);
  }
  yield insert();
  const keys = columns.filter((c) => c.pk);
  if (later.length && !keys.length) throw new Fault(`${table} has a long row and no primary key`);
  const where = keys.map((c) => `${q(c.name)}=${literal(row[c.name])}`).join(" AND ");
  for (const i of later) {
    const name = q(columns[i].name);
    for (const piece of pieces(row[columns[i].name]))
      yield `UPDATE ${q(table)} SET ${name}=${name}||${piece} WHERE ${where};`;
  }
}

/** Everything in a loaded backup as statements D1 accepts. */
export function* importStatements(db) {
  const objects = db
    .prepare("SELECT type, name, sql FROM sqlite_schema WHERE sql IS NOT NULL ORDER BY rowid")
    .all();
  const own = ownObjects(objects);
  const tables = own.filter((o) => o.type === "table");
  for (const table of tables) yield `${table.sql};`;
  for (const { name } of tables) {
    const columns = db.prepare(`PRAGMA table_info(${q(name)})`).all();
    const rows = db.prepare(`SELECT * FROM ${q(name)}`);
    rows.setReadBigInts(true);
    for (const row of rows.iterate()) yield* rowStatements(name, columns, row);
  }
  for (const other of own.filter((o) => o.type !== "table")) yield `${other.sql};`;
  yield* sequenceStatements(sequencesOf(db.prepare(SEQUENCES_SQL).all()));
}

// ---- Wrangler ----

const WRANGLER =
  process.env.HARBOR_BACKUP_WRANGLER ??
  join(SERVICE, "node_modules", "wrangler", "bin", "wrangler.js");

/** The first error Wrangler gave, without colours or links (an export prints a signed one). */
function reason(output) {
  const plain = output.replace(new RegExp(`${String.fromCharCode(27)}\\[[0-9;]*m`, "g"), "");
  const line = plain.split("\n").find((l) => l.includes("[ERROR]")) ?? "";
  return line
    .replace(/^.*\[ERROR\]\s*/, "")
    .replace(/https?:\/\/\S+/g, "<link>")
    .slice(0, 200)
    .trim();
}

/** Runs Wrangler with this same Node, and its own log in `work`, which is deleted afterwards. */
export function wrangler(args, { config, work }) {
  if (!existsSync(WRANGLER))
    throw new Fault("wrangler is not installed: run `pnpm install` in service/");
  const run = spawnSync(process.execPath, [WRANGLER, ...args, "--config", config], {
    cwd: work,
    encoding: "utf8",
    maxBuffer: 64 * 1024 * 1024,
    timeout: 15 * 60 * 1000,
    stdio: ["ignore", "pipe", "pipe"],
    env: {
      ...process.env,
      PATH: `${dirname(process.execPath)}:/usr/bin:/bin:/usr/sbin:/sbin`,
      NO_COLOR: "1",
      WRANGLER_LOG_PATH: join(work, "wrangler-logs"),
      WRANGLER_SEND_METRICS: "false",
    },
  });
  if (run.error || run.status !== 0) {
    const why = run.error?.code ?? (reason(`${run.stderr}\n${run.stdout}`) || `exit ${run.status}`);
    throw new Fault(`wrangler ${args.slice(0, 2).join(" ")} failed: ${why}`, { retry: true });
  }
  return run.stdout;
}

/** The rows of one query. `where` is ["--remote"] or ["--local", ...]. */
export function query(database, sql, where, context) {
  const out = wrangler(["d1", "execute", database, ...where, "--json", "--command", sql], context);
  try {
    return JSON.parse(out.slice(out.indexOf("[")))[0].results;
  } catch {
    throw new Fault("wrangler d1 execute gave an answer that is not JSON", { retry: true });
  }
}

/** The databases a Wrangler config names, by every name Wrangler would accept for them. */
export function configDatabases(file) {
  const text = readFileSync(file, "utf8");
  const all = (key) =>
    [...text.matchAll(new RegExp(`^\\s*${key}\\s*=\\s*"([^"]+)"`, "gm"))].map((m) => m[1]);
  return { names: all("database_name"), ids: all("database_id"), bindings: all("binding") };
}
