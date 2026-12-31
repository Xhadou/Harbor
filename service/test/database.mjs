// Accounts and sync (src/auth.ts, src/sync.ts) against SQLite in memory standing in for D1: what
// goes to the database together, what is stored when a part of it fails, and the order of the
// checks. No server and no network.
import { readFileSync } from "node:fs";
import { register as hooks } from "node:module";
import { DatabaseSync } from "node:sqlite";

// The service's sources import each other without ".ts" and use what plain stripping can't.
const loader = `
  import { readFileSync } from "node:fs";
  import { stripTypeScriptTypes } from "node:module";
  // Only the Workers runtime has "cloudflare:workers"; nothing tried here uses it.
  const WORKERS = "data:text/javascript," + encodeURIComponent(
    "export class WorkerEntrypoint {}; export const exports = {}; export const waitUntil = () => {};",
  );
  export async function resolve(name, context, next) {
    if (name === "cloudflare:workers") return { url: WORKERS, shortCircuit: true };
    if (name.startsWith("./") && context.parentURL?.endsWith(".ts") && !name.endsWith(".ts"))
      return next(name + ".ts", context);
    return next(name, context);
  }
  export async function load(url, context, next) {
    if (!url.endsWith(".ts")) return next(url, context);
    const source = stripTypeScriptTypes(readFileSync(new URL(url), "utf8"), { mode: "transform" });
    return { format: "module", source, shortCircuit: true };
  }`;
hooks("data:text/javascript," + encodeURIComponent(loader));
const auth = await import("../src/auth.ts");
const { push, state } = await import("../src/sync.ts");

let failed = 0;
const ok = (name, cond, got) => {
  if (!cond) failed += 1;
  console.log(cond ? "PASS" : "FAIL", name, cond ? "" : JSON.stringify(got)?.slice(0, 600));
};

const db = new DatabaseSync(":memory:");
db.exec(readFileSync(new URL("../schema.sql", import.meta.url), "utf8"));
/** Each entry is one trip to the database, with its statements. */
let trips = [];
/** A statement holding this text fails, as a database fault would. */
let broken = null;
const execute = (sql, args) => {
  if (broken && sql.includes(broken)) throw new Error("broken");
  const s = db.prepare(sql);
  if (/^\s*select/i.test(sql) || /\breturning\b/i.test(sql))
    return { results: s.all(...args), meta: { changes: 0 } };
  return { results: [], meta: { changes: Number(s.run(...args).changes) } };
};
const statement = (sql, args = []) => ({
  sql,
  args,
  bind: (...a) => statement(sql, a),
  run: async () => (trips.push([sql]), execute(sql, args)),
  all: async () => (trips.push([sql]), execute(sql, args)),
  first: async () => (trips.push([sql]), execute(sql, args).results[0] ?? null),
});
const env = {
  TOKEN_KEY: "local-test-key",
  DB: {
    prepare: (sql) => statement(sql),
    batch: async (list) => {
      trips.push(list.map((s) => s.sql));
      db.exec("BEGIN");
      try {
        const out = list.map((s) => execute(s.sql, s.args));
        db.exec("COMMIT");
        return out;
      } catch (e) {
        db.exec("ROLLBACK");
        throw e;
      }
    },
  },
};
const count = (table) => db.prepare(`SELECT count(*) AS n FROM ${table}`).get().n;

const call = async (handler, body, token, ip = "1.1.1.1") => {
  const request = new Request("https://service.test/x", {
    method: body ? "POST" : "GET",
    headers: {
      "CF-Connecting-IP": ip,
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
    },
    body: body && JSON.stringify(body),
  });
  trips = [];
  try {
    const r = await handler(request, env);
    return [r.status, await r.json()];
  } catch (e) {
    return [e.status ?? 500, { error: e.code ?? e.message, retryAfter: e.retryAfter }];
  }
};
const pushAs = (token, writes) =>
  call(async (request, e) => push(request, e, await auth.accountOf(request, e)), { writes }, token);

broken = "INTO sessions";
let [s, d] = await call(auth.register, { username: "sailor", password: "longenough1" });
ok("a sign-up whose session fails stores no account", s === 500 && count("users") === 0, [s, d]);
broken = null;
[s, d] = await call(auth.register, { username: "sailor", password: "longenough1" });
ok("sign-up works", s === 201 && d.token && d.refresh && count("sessions") === 1, [s, d]);
const { token, refresh, recoveryCode } = d;
[s, d] = await call(auth.register, { username: "Sailor", password: "longenough1" });
ok("a taken name is refused", s === 409 && count("users") === 1 && count("sessions") === 1, [s, d]);

[s, d] = await call(auth.login, { username: "sailor", password: "wrong-pass" });
ok(
  "a wrong password counts for the address and the name",
  s === 401 && count("attempts WHERE key LIKE 'login:%' AND n = 1") === 2,
  [s, d],
);
[s, d] = await call(auth.login, { username: "sailor", password: "longenough1" });
ok(
  "signing in reads side by side, then writes once",
  s === 200 && count("attempts WHERE key LIKE 'login:%'") === 0 && trips.length === 3,
  [s, d, trips],
);
const later = Date.now() + 600_000;
db.prepare("INSERT INTO attempts (key, n, until) VALUES (?, 10, ?)").run(
  "login:user:sailor",
  later,
);
db.prepare("INSERT INTO attempts (key, n, until) VALUES (?, 10, ?)").run(
  "login:ip:9.9.9.9",
  later + 600_000,
);
const sessions = count("sessions");
[s, d] = await call(auth.login, { username: "sailor", password: "longenough1" }, null, "9.9.9.9");
ok(
  "a locked-out sign-in is refused with the address's time first, and nothing is written",
  s === 429 && d.retryAfter > 900 && count("sessions") === sessions && count("attempts") === 3,
  [s, d],
);
db.exec("DELETE FROM attempts");

[s, d] = await call(auth.me, null, token);
ok("me is one query", s === 200 && d.user.username === "sailor" && trips.length === 1, [s, d]);
[s, d] = await call(state, null, token);
ok("state is one trip", s === 200 && d.rev === 0 && trips.length === 1, [s, d, trips]);
[s, d] = await call(state, null, "v1.bm8.bm8");
ok("a forged token reads nothing", s === 401 && trips.length === 0, [s, d, trips]);

const writes = [
  { key: "account:profiles", baseRev: 0, value: { a: 1 } },
  { key: "p1:home", baseRev: 0, value: { b: 1 } },
  { key: "p1:manga", baseRev: 7, value: {} },
  { key: "p1:nav", baseRev: 3, value: {} },
  { key: "p1:theme", baseRev: 0, clear: true },
];
[s, d] = await pushAs(token, writes);
ok(
  "a push answers each write in order, the writes in one trip",
  s === 200 &&
    d.results.map((r) => `${r.ok}${r.rev > 1e12 ? "new" : (r.rev ?? r.current.rev)}`).join() ===
      "truenew,truenew,true7,false0,true0" &&
    trips.length === 3 &&
    trips[1].length === 5,
  [s, d, trips],
);
const born = d.results[0].rev;
[s, d] = await pushAs(token, [
  { key: "account:profiles", baseRev: born, value: { a: 2 } },
  { key: "p1:home", baseRev: 0, value: { b: 2 } },
]);
ok(
  "a write that lost gets what is held, beside one that won",
  s === 200 &&
    d.results[0].rev === born + 1 &&
    d.results[1].ok === false &&
    d.results[1].current.value.b === 1,
  [s, d],
);
[s, d] = await pushAs(token, [{ key: "p1:home", baseRev: 9, clear: true }]);
ok(
  "a clear at another revision loses",
  d.results[0].ok === false && d.results[0].current.rev === born,
  d,
);
broken = "UPDATE docs";
[s, d] = await pushAs(token, [
  { key: "p1:pinned", baseRev: 0, value: 1 },
  { key: "p1:home", baseRev: born, value: 2 },
]);
ok(
  "a push that fails stores none of it",
  s === 500 && count("docs WHERE key = 'p1:pinned'") === 0,
  [s, d],
);
broken = null;
[s, d] = await pushAs(token, [{ key: "p1:home", baseRev: born, clear: true }]);
ok("a clear at the held revision", d.results[0].ok && count("docs WHERE key = 'p1:home'") === 0, d);

// The mark a device asks with: every write moves it, and nothing else does.
const since = async (n) => {
  const [status, body] = await call(
    (request, e) => state(new Request(`${request.url}?since=${n}`, request), e),
    null,
    token,
  );
  return status === 200 ? body : { status };
};
[s, d] = await call(state, null, token);
let mark = d.changes;
ok("everything comes with the mark", s === 200 && mark > 1e12 && d.docs.length === 1, [s, d]);
d = await since(mark);
ok(
  "asked with the mark there is nothing new, and no document is sent",
  d.unchanged === true && d.changes === mark && d.docs === undefined && trips.length === 1,
  [d, trips],
);
for (const odd of ["", "x", "-1", "1.5", String(mark - 1), String(mark + 1), "9".repeat(40)]) {
  d = await since(odd);
  ok(`asked with "${odd.slice(0, 16)}" everything comes`, d.docs?.length === 1 && !d.unchanged, d);
}
for (const [what, write] of [
  ["a new document", { key: "p1:home", baseRev: 0, value: { c: 1 } }],
  ["a changed document", { key: "account:profiles", baseRev: born + 1, value: { a: 3 } }],
]) {
  [s, d] = await pushAs(token, [write]);
  const took = d.results[0].ok;
  d = await since(mark);
  ok(`${what} moves the mark`, took && d.changes > mark && d.docs.length === 2, d);
  mark = d.changes;
}
const home = d.docs.find((x) => x.key === "p1:home");
[s, d] = await pushAs(token, [{ key: "p1:home", baseRev: home.rev, clear: true }]);
d = await since(mark);
ok("a cleared document moves the mark", d.changes > mark && d.docs.length === 1, d);
mark = d.changes;
[s, d] = await pushAs(token, [{ key: "p1:home", baseRev: 0, value: { c: 2 } }]);
const again = d.results[0].rev;
ok("a document that comes back never has a revision it had", again > home.rev, [home.rev, again]);
[s, d] = await pushAs(token, [{ key: "p1:home", baseRev: home.rev, value: { c: 1 } }]);
ok(
  "so a device from before the clear can't write over it",
  d.results[0].ok === false && d.results[0].current.value.c === 2,
  d,
);
mark = (await since(0)).changes;
broken = "UPDATE docs";
await pushAs(token, [{ key: "p1:home", baseRev: again, value: { c: 3 } }]);
broken = null;
ok("a push that fails leaves the mark", (await since(mark)).unchanged === true, mark);
// An earlier day's database: the mark is behind the clock, and what is written next passes it.
db.exec("UPDATE changes SET n = 5");
await pushAs(token, [{ key: "p1:home", baseRev: again, value: { c: 3 } }]);
// The tests' own writes come faster than the clock, so it may be a moment behind them.
ok("after a restore the mark goes by the clock", (await since(mark)).changes > mark - 1000, mark);
// A clock that stands still, or goes back.
const ahead = Date.now() + 86_400_000;
db.prepare("UPDATE changes SET n = ?").run(ahead);
await pushAs(token, [{ key: "p1:home", baseRev: again + 1, value: { c: 4 } }]);
ok("a clock behind it still moves the mark", (await since(ahead)).changes === ahead + 1, ahead);
db.exec("DELETE FROM changes");
d = await since(mark);
ok("without a mark everything comes", d.docs?.length === 2 && d.changes === undefined, d);

// The database is put back to an earlier day while a device remembers what came after.
{
  const before = db.prepare("SELECT account, key, rev, value FROM docs ORDER BY key").all();
  const sql = readFileSync(new URL("../scripts/new-revisions.sql", import.meta.url), "utf8");
  const started = Math.floor(Date.now() / 1000) * 1000;
  db.exec(sql);
  const after = db.prepare("SELECT account, key, rev, value FROM docs ORDER BY key").all();
  ok(
    "documents put back get revisions nobody has seen, and stay as they are",
    after.every((r, i) => r.rev >= started && r.rev > before[i].rev && r.value === before[i].value),
    [before, after],
  );
  db.exec(sql);
  const again = db.prepare("SELECT rev FROM docs ORDER BY key").all();
  ok(
    "and new ones each time",
    again.every((r, i) => r.rev > after[i].rev),
    again,
  );
}

[s, d] = await call(auth.refresh, { refresh });
ok("a renewal is a read and a write", s === 200 && trips.length === 2 && d.user.id, [s, d, trips]);
const renewed = d;
[s, d] = await call(auth.sessionForDevice, { refresh: "no.no" }, renewed.token);
ok("another device needs the session", s === 401 && d.error === "refresh_invalid", [s, d]);
const userId = renewed.user.id;
db.prepare("INSERT INTO attempts (key, n, until) VALUES (?, 10, ?)").run(`device:${userId}`, later);
[s, d] = await call(auth.sessionForDevice, { refresh: "no.no" }, renewed.token);
ok("a limit isn't told to a token without its session", s === 401, [s, d]);
let before = count("sessions");
[s, d] = await call(auth.sessionForDevice, { refresh: renewed.refresh }, renewed.token);
ok("and holds with it", s === 429 && count("sessions") === before, [s, d]);
db.exec("DELETE FROM attempts");
[s, d] = await call(auth.sessionForDevice, { refresh: renewed.refresh }, renewed.token);
ok(
  "another device is signed in and counted",
  s === 201 && count("sessions") === before + 1 && count("attempts WHERE n = 1") === 1,
  [s, d],
);

const held = db.prepare("SELECT hash, recovery FROM users").get();
before = count("sessions");
broken = "DELETE FROM sessions";
[s, d] = await call(auth.recover, {
  username: "sailor",
  recoveryCode,
  newPassword: "another-pass1",
});
const after = db.prepare("SELECT hash, recovery FROM users").get();
ok(
  "a recovery that fails changes nothing",
  s === 500 &&
    after.hash === held.hash &&
    after.recovery === held.recovery &&
    count("sessions") === before,
  [s, d],
);
broken = null;
[s, d] = await call(auth.recover, {
  username: "sailor",
  recoveryCode,
  newPassword: "another-pass1",
});
ok(
  "a recovery leaves one session, the new one",
  s === 200 && d.recoveryCode && count("sessions") === 1,
  [s, d],
);

db.exec("DELETE FROM users");
[s, d] = await call(state, null, d.token);
ok("a deleted account's token reads nothing", s === 401 && d.docs === undefined, [s, d]);

console.log(failed ? `${failed} failed` : "all passed");
process.exit(failed ? 1 : 0);
