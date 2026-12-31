// Puts a backup made by backup.mjs into a local database, or into a NEW, empty one on Cloudflare that
// you name. It refuses the production database, whatever name it is given by, and never replaces rows.
//
//   node scripts/restore.mjs <backup.sql.gz> --local <empty folder>
//   node scripts/restore.mjs <backup.sql.gz> --database <name of a new database>
//
// Use this instead of `wrangler d1 execute --file`: D1 refuses statements over 100,000 bytes and a
// large document or a profile picture is longer than that, so long rows are written in pieces here.
//
// A real restore, in order. (Damage from the last few days and an account that still works: use
// `wrangler d1 time-travel` instead, it loses less, and scripts/new-revisions.sql right after it.)
//  1. Pick a copy from before the damage and try it with --local first; look around with
//     `wrangler dev --persist-to <that folder>`.
//  2. `npx wrangler d1 create harbor-service-2`, then this script with --database harbor-service-2.
//  3. Put the new name and id in wrangler.toml, then `npx wrangler deploy`.
//     On a NEW CLOUDFLARE ACCOUNT, installed apps do not find the restored service: its address
//     (harbor-service.<account name>.workers.dev) is written into every released app, and a new
//     account has another name. The data is safe, but people get back in only by updating the app.
//      - Secrets, each with `npx wrangler secret put` (Env in src/util.ts): TOKEN_KEY (a new one will
//        do), TVDB_KEY, ADMIN_KEY, MAL_CLIENT_ID, and ANILIST_CLIENT_ID if it was set. On GitHub, the
//        repository secret SERVICE_ADMIN_KEY must be the same value as ADMIN_KEY.
//      - `cd relay && npx wrangler deploy` too: the public Watch Together relay changes its address
//        the same way, and apps lose it until they are updated.
//      - Write the new addresses into the apps: src/lib/config/endpoints.ts (Mac React, Windows),
//        HarborAccount.swift (Mac Swift, iPhone), Profiles.kt (Android TV); for the relay
//        src/lib/together/relay-version.ts and RoomRules.swift. `git grep workers.dev` shows any
//        others. Also BASE in .github/workflows/imdb-refresh.yml and rankings-refresh.yml, and the
//        redirect addresses registered with MyAnimeList and AniList (README, "Deploy").
//      - Release every app, and say on the releases page that the update is needed.
//  4. Accounts deleted since the copy was made are back in it, and have to go again. Compare
//     `SELECT id, username FROM users` with the old database: an id only the restored one has was
//     deleted. If the old database is lost, compare with the newest copy; what was deleted after that
//     one cannot be known, except from email, so say publicly what day the data is from and that an
//     account deleted since then has to be deleted once more. Remove each with
//     `POST /admin/profile` {"handle","action":"delete"}.
//  5. `POST /admin/cleanup`, so reports and shared collections past their time go too.
//  6. Run refresh-imdb.mjs and refresh-rankings.mjs: their tables are empty.
//  7. Everyone has to sign in again; sessions are not in a backup. Sign in on one device and check
//     a profile before telling anyone.
//  8. Delete the old database once the new one has been fine for a while.
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join, resolve } from "node:path";
import {
  checkTables,
  configDatabases,
  countRows,
  COUNTS_SQL,
  Fault,
  importStatements,
  KEEP,
  loadDump,
  OBJECTS_SQL,
  ownObjects,
  PRODUCTION,
  query,
  readBackup,
  sequencesOf,
  SEQUENCES_SQL,
  SERVICE,
  wrangler,
} from "./backup-lib.mjs";

const CONFIG = join(SERVICE, "wrangler.toml");

function refuseProduction(name) {
  const { names, ids, bindings } = configDatabases(CONFIG);
  const wanted = name.trim().toLowerCase();
  if ([PRODUCTION, ...names, ...ids, ...bindings].some((n) => n.toLowerCase() === wanted))
    throw new Fault("that is the production database; create a new one and name that");
  if (!/^[a-z0-9][a-z0-9_-]*$/i.test(name)) throw new Fault("that is not a database name");
}

function restore([file, mode, target, ...rest]) {
  if (!file || !target || rest.length || !["--local", "--database"].includes(mode))
    throw new Fault("usage: restore.mjs <backup.sql.gz> --local <folder> | --database <new name>");
  const remote = mode === "--database";
  if (remote) refuseProduction(target);

  const { about, sql } = readBackup(file);
  const db = loadDump(sql);
  const counts = countRows(db);
  if (KEEP.some((table) => counts[table] !== about.counts[table]))
    throw new Fault("the backup does not hold the rows it says it does");
  checkTables(
    ownObjects(db.prepare(OBJECTS_SQL).all())
      .filter((o) => o.type === "table")
      .map((o) => o.name),
    "the backup",
  );

  const work = mkdtempSync(join(tmpdir(), "harbor-restore-"));
  try {
    let database;
    let where;
    let config;
    if (remote) {
      // A config that names no database, so the name can only mean one on the account.
      config = join(work, "wrangler.toml");
      writeFileSync(config, 'name = "harbor-restore"\ncompatibility_date = "2026-11-01"\n');
      database = target;
      where = ["--remote"];
      const info = wrangler(["d1", "info", database, "--json"], { config, work });
      const { uuid } = JSON.parse(info.slice(info.indexOf("{")));
      if (!uuid || configDatabases(CONFIG).ids.includes(uuid))
        throw new Fault("that is the production database under another name");
    } else {
      config = CONFIG;
      database = configDatabases(CONFIG).names[0];
      mkdirSync(target, { recursive: true, mode: 0o700 });
      where = ["--local", "--persist-to", resolve(target)];
    }
    const context = { config, work };
    if (ownObjects(query(database, OBJECTS_SQL, where, context)).length)
      throw new Fault("the target already has tables; restore into an empty database");

    const input = join(work, "import.sql");
    // Devices still remember later revisions than the copy has.
    const anew = readFileSync(join(SERVICE, "scripts/new-revisions.sql"), "utf8");
    writeFileSync(input, [...importStatements(db), anew].join("\n"), { mode: 0o600 });
    wrangler(["d1", "execute", database, ...where, "-y", "--file", input], context);

    const got = query(database, COUNTS_SQL, where, context)[0];
    const short = KEEP.filter((table) => got[table] !== counts[table]);
    if (short.length) throw new Fault(`restored, but rows are missing in ${short.join(", ")}`);
    const wanted = sequencesOf(db.prepare(SEQUENCES_SQL).all());
    const sequences = sequencesOf(query(database, SEQUENCES_SQL, where, context));
    if (Object.keys(wanted).some((name) => sequences[name] !== wanted[name]))
      throw new Fault("restored, but new rows could be given ids that were used before");
    const total = KEEP.reduce((sum, table) => sum + counts[table], 0);
    console.log(`Restored ${total} rows from ${about.at}; every table has the rows it should.`);
    if (remote) console.log("Next: steps 3 to 8 at the top of service/scripts/restore.mjs.");
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}

process.umask(0o077);
try {
  restore(process.argv.slice(2));
} catch (e) {
  console.error(e instanceof Fault ? e.message : `unexpected ${e.name} ${e.code ?? ""}`.trim());
  process.exitCode = 1;
}
