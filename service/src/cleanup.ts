import { adminOnly } from "./moderation";
import { type Env, json, readJson } from "./util";

/**
 * How long profile reports are kept, counted from when they were sent: a report that was dealt
 * with or dismissed goes after 30 days, one nobody has looked at after 90. PRIVACY.md says this.
 */
export const CLOSED_DAYS = 30;
export const OPEN_DAYS = 90;

const DAY = 24 * 60 * 60 * 1000;

export async function cleanup(env: Env, closedDays = CLOSED_DAYS, openDays = OPEN_DAYS): Promise<{ reports: number; attempts: number }> {
  const now = Date.now();
  const closed = new Date(now - closedDays * DAY).toISOString();
  const open = new Date(now - openDays * DAY).toISOString();
  const reports = await env.DB.prepare(
    `DELETE FROM reports WHERE kind = 'profile' AND (
       (json_extract(body, '$.status') != 'open' AND at <= ?) OR at <= ?)`,
  )
    .bind(closed, open)
    .run();
  // Counters for rate limits that ran out long ago (the Simkl daily counters are kept).
  const attempts = await env.DB.prepare("DELETE FROM attempts WHERE until < ? AND key NOT LIKE 'simkl:%'")
    .bind(now - DAY)
    .run();
  return { reports: reports.meta.changes ?? 0, attempts: attempts.meta.changes ?? 0 };
}

/** The same job on demand, with shorter limits if given (the test uses this). */
export async function runCleanup(request: Request, env: Env): Promise<Response> {
  await adminOnly(request, env);
  const body = await readJson(request, 1024).catch(() => ({}) as Record<string, unknown>);
  const days = (v: unknown, fallback: number) => (typeof v === "number" && v >= 0 && v <= 3650 ? v : fallback);
  return json(await cleanup(env, days(body.closedDays, CLOSED_DAYS), days(body.openDays, OPEN_DAYS)));
}
