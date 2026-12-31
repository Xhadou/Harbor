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

export async function state(request: Request, env: Env): Promise<Response> {
  const rows = await readAsAccount<Row>(request, env, (account) =>
    env.DB.prepare("SELECT key, rev, at, value FROM docs WHERE account = ?").bind(account),
  );
  const docs = rows.map(doc);
  return json({
    rev: docs.reduce((m, d) => Math.max(m, d.rev), 0),
    serverTime: new Date().toISOString(),
    docs,
  });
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
  // A new or cleared document starts again from 1, but only for a device that knows it is
  // absent (revision 0). A device still holding an older revision gets a conflict carrying
  // the empty document, so a clear made elsewhere is not silently undone.
  if (w.baseRev === 0)
    return env.DB.prepare(
      // The account may have been deleted since the request was let in.
      "INSERT INTO docs (account, key, rev, at, value) SELECT id, ?, 1, ?, ? FROM users WHERE id = ? ON CONFLICT DO NOTHING",
    ).bind(w.key, at, value, account);
  return env.DB.prepare(
    "UPDATE docs SET rev = rev + 1, at = ?, value = ? WHERE account = ? AND key = ? AND rev = ?",
  ).bind(at, value, account, w.key, w.baseRev);
}

/**
 * Stores the writes in one transaction and one trip. A write that lost reports what the server
 * holds; for an absent document that is rev 0.
 */
async function apply(env: Env, account: string, writes: Write[]) {
  if (!writes.length) return [];
  const at = new Date().toISOString();
  const done = await env.DB.batch(writes.map((w) => statement(env, account, w, at)));
  const lost = writes.filter((_, i) => !done[i]!.meta.changes).map((w) => w.key);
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
    if (done[i]!.meta.changes) return { key: w.key, ok: true, rev: w.clear ? 0 : w.baseRev + 1 };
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
