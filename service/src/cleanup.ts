import { adminOnly } from "./moderation";
import { type Env, json } from "./util";

/**
 * How long things are kept, counted from when they were sent; PRIVACY.md says the same.
 * Profile reports: dealt with or dismissed after 30 days, unlooked-at after 90.
 * Bug reports and the rating prompt's answers: 90 days.
 * Collections sent to a friend, and the notice about them: 30 days.
 * A TV's request to a phone: once its ten minutes are up.
 */
export const CLOSED_DAYS = 30;
export const OPEN_DAYS = 90;
export const OTHER_DAYS = 90;
export const SHARE_DAYS = 30;

const DAY = 24 * 60 * 60 * 1000;

export async function cleanup(env: Env): Promise<{
  reports: number;
  others: number;
  shares: number;
  attempts: number;
  handovers: number;
}> {
  const now = Date.now();
  const iso = (days: number) => new Date(now - days * DAY).toISOString();
  const reports = await env.DB.prepare(
    `DELETE FROM reports WHERE kind = 'profile' AND (
       (json_extract(body, '$.status') != 'open' AND at <= ?) OR at <= ?)`,
  )
    .bind(iso(CLOSED_DAYS), iso(OPEN_DAYS))
    .run();
  const others = await env.DB.prepare(
    "DELETE FROM reports WHERE kind IN ('bug', 'feedback') AND at <= ?",
  )
    .bind(iso(OTHER_DAYS))
    .run();
  const cut = now - SHARE_DAYS * DAY;
  const shares = await env.DB.prepare("DELETE FROM shares WHERE at <= ?").bind(cut).run();
  await env.DB.prepare("DELETE FROM notifications WHERE type = 'collection-share' AND at <= ?")
    .bind(cut)
    .run();
  // Counters for rate limits that ran out long ago (the Simkl daily counters are kept).
  const attempts = await env.DB.prepare(
    "DELETE FROM attempts WHERE until < ? AND key NOT LIKE 'simkl:%'",
  )
    .bind(now - DAY)
    .run();
  const handovers = await env.DB.prepare("DELETE FROM handovers WHERE expires <= ?")
    .bind(now)
    .run();
  return {
    reports: reports.meta.changes ?? 0,
    others: others.meta.changes ?? 0,
    shares: shares.meta.changes ?? 0,
    attempts: attempts.meta.changes ?? 0,
    handovers: handovers.meta.changes ?? 0,
  };
}

/** The same job on demand. */
export async function runCleanup(request: Request, env: Env): Promise<Response> {
  await adminOnly(request, env);
  return json(await cleanup(env));
}
