import { readAsAccount } from "./auth";
import { type Env, HttpError, json } from "./util";

/** The sections the apps sync (src/lib/profile-sync/types.ts), and nothing else. */
const PROFILE_SECTIONS = new Set([
  "home",
  "anime",
  "nav",
  "catalogs",
  "pinned",
  "collrows",
  "services",
  "detail",
  "lists",
  "page.movies",
  "page.shows",
  "page.kids",
  "page.discover",
  "settings",
  "theme",
  "playerlayout",
  "library",
  "vault",
  "sealed.library",
  "sealed.watching",
  "sealed.watched",
]);
const ACCOUNT_SECTIONS = new Set([
  "profiles",
  "watchedby",
  "vaultkeys",
  "vaultlink",
  "devices",
  "sealed.watchedby",
]);
/**
 * Profile sections the apps no longer sync. Older apps still send them: each such write is
 * answered as accepted at the revision it named and not stored, so the rest of the push goes
 * through and the app stops resending it.
 */
const RETIRED_SECTIONS = new Set(["manga"]);

function retired(key: unknown): boolean {
  if (typeof key !== "string" || key.length > 120) return false;
  const cut = key.lastIndexOf(":");
  return cut > 0 && key.slice(0, cut) !== "account" && RETIRED_SECTIONS.has(key.slice(cut + 1));
}

// The apps' own limits (src/lib/profile-sync/limits.ts), enforced here as well.
const KB = 1024;
const SECTION_LIMIT: Record<string, number> = {
  settings: 32 * KB,
  theme: 8 * KB,
  playerlayout: 16 * KB,
};
const DEFAULT_LIMIT = 96 * KB;
const MAX_WRITES = 16;
const MAX_PUSH_BYTES = 192 * KB;

function section(key: unknown): string | null {
  if (typeof key !== "string" || key.length > 120) return null;
  const cut = key.lastIndexOf(":");
  if (cut <= 0) return null;
  const scope = key.slice(0, cut);
  const name = key.slice(cut + 1);
  if (scope === "account") return ACCOUNT_SECTIONS.has(name) ? name : null;
  return PROFILE_SECTIONS.has(name) && /^[A-Za-z0-9_.-]{1,80}$/.test(scope) ? name : null;
}

type Row = { key: string; rev: number; at: string; value: string };

function doc(row: Row) {
  return { key: row.key, rev: row.rev, at: row.at, value: JSON.parse(row.value) as unknown };
}

/**
 * The account's documents. With `?since=` (the `changes` of an earlier answer) only that nothing
 * was written meanwhile, where nothing was: the documents are then neither read nor sent.
 */
export async function state(request: Request, env: Env): Promise<Response> {
  const asked = new URL(request.url).searchParams.get("since") ?? "";
  const since = /^\d{1,15}$/.test(asked) ? Number(asked) : -1;
  // One statement, so that the mark is the one of exactly these documents. It answers with a row
  // of its own where there are none.
  const rows = await readAsAccount<{ changes: number | null } & Partial<Row>>(
    request,
    env,
    (account) =>
      env.DB.prepare(
        `SELECT c.n AS changes, d.key, d.rev, d.at, d.value
         FROM (SELECT ? AS account) a
         LEFT JOIN changes c ON c.account = a.account
         LEFT JOIN docs d ON d.account = a.account AND c.n IS NOT ?`,
      ).bind(account, since),
  );
  const changes = rows[0]?.changes ?? undefined;
  const serverTime = new Date().toISOString();
  if (changes === since) return json({ serverTime, changes, unchanged: true });
  const docs = rows.filter((r) => r.key != null).map((r) => doc(r as Row));
  return json({ rev: docs.reduce((m, d) => Math.max(m, d.rev), 0), serverTime, changes, docs });
}

type Write = { key: string; baseRev: number; value?: unknown; clear?: boolean };

/** One write as one statement, which changes nothing unless the document is where it says. */
function statement(env: Env, account: string, w: Write, at: string): D1PreparedStatement {
  if (w.clear)
    return env.DB.prepare("DELETE FROM docs WHERE account = ? AND key = ? AND rev = ?").bind(
      account,
      w.key,
      w.baseRev,
    );
  const value = JSON.stringify(w.value);
  // A new or cleared document starts anew, but only for a device that knows it is absent
  // (revision 0). A device still holding an older revision gets a conflict carrying the empty
  // document, so a clear made elsewhere is not silently undone. It starts from the account's
  // mark, which no document of it ever reached: a device that remembers a revision from before
  // the clear can't meet the same number again with something else in it.
  if (w.baseRev === 0)
    return env.DB.prepare(
      // The account may have been deleted since the request was let in.
      "INSERT INTO docs (account, key, rev, at, value) SELECT u.id, ?, c.n, ?, ? FROM users u JOIN changes c ON c.account = u.id WHERE u.id = ? ON CONFLICT DO NOTHING RETURNING rev",
    ).bind(w.key, at, value, account);
  return env.DB.prepare(
    "UPDATE docs SET rev = rev + 1, at = ?, value = ? WHERE account = ? AND key = ? AND rev = ?",
  ).bind(at, value, account, w.key, w.baseRev);
}

/**
 * Raises the account's mark, which every write does first and in its transaction. Never a number
 * it had before, also after the database was put back to an earlier day: it follows the clock.
 */
function raise(env: Env, account: string): D1PreparedStatement {
  return env.DB.prepare(
    "INSERT INTO changes (account, n) SELECT id, ? FROM users WHERE id = ? ON CONFLICT (account) DO UPDATE SET n = max(n + 1, excluded.n)",
  ).bind(Date.now(), account);
}

/**
 * Stores the writes in one transaction and one trip. A write that lost reports what the server
 * holds; for an absent document that is rev 0.
 */
async function apply(env: Env, account: string, writes: Write[]) {
  if (!writes.length) return [];
  const at = new Date().toISOString();
  const [, ...done] = await env.DB.batch<{ rev: number }>([
    raise(env, account),
    ...writes.map((w) => statement(env, account, w, at)),
  ]);
  // A new document says which revision it got; the others say that they changed something.
  const taken = writes.map((w, i) => {
    if (w.clear || w.baseRev !== 0)
      return done[i]!.meta.changes ? (w.clear ? 0 : w.baseRev + 1) : null;
    return done[i]!.results[0]?.rev ?? null;
  });
  const lost = writes.filter((_, i) => taken[i] === null).map((w) => w.key);
  const held = lost.length
    ? (
        await env.DB.prepare(
          "SELECT key, rev, at, value FROM docs WHERE account = ? AND key IN (SELECT value FROM json_each(?))",
        )
          .bind(account, JSON.stringify(lost))
          .all<Row>()
      ).results
    : [];
  return writes.map((w, i) => {
    if (taken[i] !== null) return { key: w.key, ok: true, rev: taken[i] };
    const row = held.find((r) => r.key === w.key);
    // Clearing what isn't there is already done.
    if (w.clear && !row) return { key: w.key, ok: true, rev: 0 };
    return {
      key: w.key,
      ok: false,
      current: row ? doc(row) : { key: w.key, rev: 0, at: "", value: null },
    };
  });
}

export async function push(request: Request, env: Env, account: string): Promise<Response> {
  const text = await request.text();
  if (text.length > MAX_PUSH_BYTES * 2) throw new HttpError(413, "too_large");
  let body: { writes?: unknown };
  try {
    body = JSON.parse(text) as { writes?: unknown };
  } catch {
    throw new HttpError(422, "validation", "invalid");
  }
  const writes = body.writes;
  if (!Array.isArray(writes) || writes.length === 0)
    throw new HttpError(422, "validation", "no_writes");
  if (writes.length > MAX_WRITES) throw new HttpError(413, "too_many_writes");
  let total = 0;
  for (const w of writes as Write[]) {
    if (w && retired(w.key)) continue;
    const name = w ? section(w.key) : null;
    if (!w || !name) return json({ error: "Unknown section.", key: w?.key }, 422);
    if (typeof w.baseRev !== "number" || !Number.isInteger(w.baseRev) || w.baseRev < 0) {
      return json({ error: "Bad revision.", key: w.key }, 422);
    }
    if (w.clear !== true) {
      if (w.value === undefined || w.value === null)
        return json({ error: "No value.", key: w.key }, 422);
      const bytes = new TextEncoder().encode(JSON.stringify(w.value)).length;
      if (bytes > (SECTION_LIMIT[name] ?? DEFAULT_LIMIT))
        return json({ error: "Document too large.", key: w.key }, 413);
      total += bytes;
    }
  }
  if (total > MAX_PUSH_BYTES) throw new HttpError(413, "too_large");
  const applied = await apply(
    env,
    account,
    (writes as Write[]).filter((w) => !retired(w.key)),
  );
  let next = 0;
  const results = (writes as Write[]).map((w) => {
    if (!retired(w.key)) return applied[next++]!;
    const rev =
      typeof w.baseRev === "number" && Number.isInteger(w.baseRev) && w.baseRev >= 0
        ? w.baseRev
        : 0;
    return { key: w.key, ok: true, rev };
  });
  return json({ serverTime: new Date().toISOString(), results });
}
