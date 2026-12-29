// Copies the service's database to a private folder on this Mac, checks the copy, and thins out old
// ones. Nothing here writes to the database; Cloudflare holds other requests to it for the seconds an
// export runs.
//
//   node scripts/backup.mjs               one backup now
//   node scripts/backup.mjs --scheduled   what launchd runs (backup-schedule.sh): does nothing if
//                                         there is a copy from the last 12 hours, tries again when
//                                         the network is not up yet, notifies on failure
//   node scripts/backup.mjs --local       from a local database (tests); needs HARBOR_BACKUP_DIR
//
// HARBOR_BACKUP_DIR      where copies go (default ~/Library/Application Support/Harbor Service Backups)
// HARBOR_BACKUP_CONFIG   the Wrangler config that names the database (default service/wrangler.toml)
//
// A copy holds password hashes, usernames, friends and activity: keep the folder on this Mac, never
// in a repository. It relies on FileVault for encryption, so there is no key to lose.
import { spawnSync } from "node:child_process";
import {
  chmodSync,
  closeSync,
  existsSync,
  fsyncSync,
  lstatSync,
  mkdirSync,
  mkdtempSync,
  openSync,
  readdirSync,
  readFileSync,
  realpathSync,
  renameSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { homedir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { gzipSync } from "node:zlib";
import {
  backupName,
  backupTime,
  checkMinimum,
  checkTables,
  configDatabases,
  countRows,
  COUNTS_SQL,
  expired,
  Fault,
  importStatements,
  KEEP,
  loadDump,
  OBJECTS_SQL,
  ownObjects,
  packText,
  query,
  readBackup,
  SCHEMA,
  schemaTables,
  sequencesOf,
  SEQUENCES_SQL,
  sequenceStatements,
  SERVICE,
  wrangler,
} from "./backup-lib.mjs";

const args = process.argv.slice(2);
const LOCAL = args.includes("--local");
const SCHEDULED = args.includes("--scheduled");
const CONFIG = resolve(process.env.HARBOR_BACKUP_CONFIG ?? join(SERVICE, "wrangler.toml"));
const DIR = resolve(
  process.env.HARBOR_BACKUP_DIR ??
    join(homedir(), "Library", "Application Support", "Harbor Service Backups"),
);
const FRESH = 12 * 60 * 60 * 1000;
const RETRY_WAITS = (process.env.HARBOR_BACKUP_RETRY_WAITS ?? "60,300").split(",").map(Number);
const WORK = /^\.harbor-work-(\d+)-[A-Za-z0-9]{6}$/;

const log = (line) => console.log(`${new Date().toISOString()} ${line}`);

function notify(message) {
  spawnSync(process.env.HARBOR_BACKUP_OSASCRIPT ?? "/usr/bin/osascript", [
    "-e",
    "on run argv",
    "-e",
    'display notification (item 1 of argv) with title "Harbor backup failed"',
    "-e",
    "end run",
    message,
  ]);
}

function prepareFolder() {
  // Checked on the nearest folder that exists, so a refused one is not created first.
  let at = DIR;
  while (!existsSync(at)) at = dirname(at);
  for (at = realpathSync(at); ; at = dirname(at)) {
    if (existsSync(join(at, ".git")))
      throw new Fault("the backup folder is inside a git repository; choose another");
    if (at === dirname(at)) break;
  }
  mkdirSync(DIR, { recursive: true, mode: 0o700 });
  if (statSync(DIR).mode & 0o077)
    throw new Fault(`other users can open the backup folder; run: chmod 700 "${DIR}"`);
  if (process.platform !== "darwin") return;
  // Time Machine would keep copies long after the ones here are gone. tmutil takes ten seconds, so
  // it is only asked when its mark is not on the folder yet.
  const mark = "com.apple.metadata:com_apple_backup_excludeItem";
  if (
    spawnSync("/usr/bin/xattr", ["-p", mark, DIR]).status !== 0 &&
    spawnSync("/usr/bin/tmutil", ["addexclusion", DIR]).status !== 0
  )
    log("warning: could not exclude the folder from Time Machine, which may keep copies longer");
  const vault = spawnSync("/usr/bin/fdesetup", ["status"], { encoding: "utf8" });
  if (!/FileVault is On/.test(vault.stdout ?? ""))
    log("warning: FileVault is not on, so the copies are not encrypted on this disk");
}

const running = (pid) => {
  try {
    process.kill(pid, 0);
    return true;
  } catch (e) {
    return e.code !== "ESRCH";
  }
};

/** Working folders of runs that were killed; they can hold a readable export. */
function clearLeftovers() {
  for (const name of readdirSync(DIR)) {
    const m = WORK.exec(name);
    if (m && !running(Number(m[1]))) rmSync(join(DIR, name), { recursive: true, force: true });
  }
}

const copies = () =>
  readdirSync(DIR)
    .filter((name) => backupTime(name) !== null && lstatSync(join(DIR, name)).isFile())
    .sort();

function makeCopy(work) {
  const database = configDatabases(CONFIG).names[0];
  if (!database) throw new Fault("the Wrangler config names no database");
  const where = [LOCAL ? "--local" : "--remote"];
  const context = { config: CONFIG, work };

  const objects = ownObjects(query(database, OBJECTS_SQL, where, context));
  checkTables(
    objects.filter((o) => o.type === "table").map((o) => o.name),
    "the database",
  );
  const before = query(database, COUNTS_SQL, where, context)[0];

  // Two exports: the structure of every table, then the rows of the kept ones only, so the large
  // rebuildable tables do not make the database wait.
  const parts = [["--no-data"], ["--no-schema", ...KEEP.flatMap((table) => ["--table", table])]];
  const exported = parts
    .map((options, i) => {
      const output = join(work, `part-${i}.sql`);
      wrangler(["d1", "export", database, ...where, "-y", "--output", output, ...options], context);
      if (!existsSync(output)) throw new Fault("wrangler wrote no export", { retry: true });
      return readFileSync(output, "utf8");
    })
    .join("\n");
  const after = query(database, COUNTS_SQL, where, context)[0];
  // Read after the rows, so it is never behind them.
  const sequences = sequencesOf(query(database, SEQUENCES_SQL, where, context));
  const sql = [exported, ...sequenceStatements(sequences), ""].join("\n");

  const db = loadDump(sql);
  const loaded = ownObjects(db.prepare(OBJECTS_SQL).all());
  const names = (list) => list.map((o) => `${o.type} ${o.name}`).join();
  if (names(loaded) !== names(objects))
    throw new Fault("the export lacks part of the database's structure", { retry: true });
  const counts = countRows(db);
  for (const table of KEEP) {
    // People may use the service meanwhile, so between the two counts is right too.
    const low = Math.min(before[table], after[table]);
    const high = Math.max(before[table], after[table]);
    if (counts[table] < low || counts[table] > high)
      throw new Fault(`the export does not have every row of ${table}`, { retry: true });
  }
  checkMinimum(counts);
  // Throws if there is a row that could not be put back.
  for (const _ of importStatements(db));
  db.close();
  return { sql, counts };
}

/** Half the people or documents gone since the last copy: kept, but nothing older is deleted. */
function shrunk(counts, previous) {
  if (!previous) return null;
  let old;
  try {
    old = readBackup(join(DIR, previous)).about.counts;
  } catch {
    return "the previous copy cannot be read";
  }
  const table = ["users", "docs"].find((t) => old[t] >= 10 && counts[t] < old[t] / 2);
  return table ? `${table} has less than half the rows of the previous copy` : null;
}

function save(work, { sql, counts }) {
  const at = new Date();
  const name = backupName(at);
  const temporary = join(work, name);
  writeFileSync(temporary, gzipSync(packText({ v: 1, at: at.toISOString(), counts }, sql)), {
    mode: 0o600,
  });
  const file = openSync(temporary, "r");
  fsyncSync(file);
  closeSync(file);
  // What was written, not what was meant to be.
  const back = countRows(loadDump(readBackup(temporary).sql));
  if (JSON.stringify(back) !== JSON.stringify(counts))
    throw new Fault("the compressed copy does not match the export", { retry: true });
  chmodSync(temporary, 0o600);
  if (existsSync(join(DIR, name))) throw new Fault("a copy with this second's name exists");
  renameSync(temporary, join(DIR, name));
  return name;
}

function backup() {
  prepareFolder();
  clearLeftovers();
  const had = copies();
  if (SCHEDULED && had.length && Math.abs(Date.now() - backupTime(had.at(-1))) < FRESH) {
    log("a recent copy exists; nothing to do");
    return;
  }
  const work = mkdtempSync(join(DIR, `.harbor-work-${process.pid}-`));
  try {
    const copy = makeCopy(work);
    const problem = shrunk(copy.counts, had.at(-1));
    const name = save(work, copy);
    if (problem)
      throw new Fault(`saved ${name}, but ${problem}; no old copy was deleted. Look now`);
    const old = expired(copies(), Date.now());
    for (const file of old) rmSync(join(DIR, file));
    log(
      `ok ${name}, ${Math.ceil(statSync(join(DIR, name)).size / 1024)} KB; ${copies().length} kept, ${old.length} deleted`,
    );
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}

async function main() {
  process.umask(0o077);
  if (args.some((a) => !["--local", "--scheduled"].includes(a)))
    throw new Fault("unknown option; see the top of backup.mjs");
  if (LOCAL && !process.env.HARBOR_BACKUP_DIR)
    throw new Fault("--local needs HARBOR_BACKUP_DIR, so test data never joins the real copies");
  checkTables(schemaTables(readFileSync(SCHEMA, "utf8")), "schema.sql");
  for (let tries = 0; ; tries += 1) {
    try {
      return backup();
    } catch (e) {
      if (!SCHEDULED || !e.retry || tries >= RETRY_WAITS.length) throw e;
      log(`trying again: ${e.message}`);
      await new Promise((done) => setTimeout(done, RETRY_WAITS[tries] * 1000));
    }
  }
}

try {
  await main();
} catch (e) {
  // Anything not worded by us could quote data, so only its kind is logged.
  const message = e instanceof Fault ? e.message : `unexpected ${e.name} ${e.code ?? ""}`.trim();
  log(`FAILED ${message}`);
  if (SCHEDULED) notify(message);
  process.exitCode = 1;
}
