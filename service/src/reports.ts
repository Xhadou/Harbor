import { type Env, HttpError, json, rateLimited, readJson } from "./util";

const TEXT_LIMIT = 4000;
const DIAGNOSTICS_LIMIT = 24 * 1024;

async function limited(env: Env, request: Request, kind: string, max: number): Promise<void> {
  const key = `${kind}:${request.headers.get("CF-Connecting-IP") ?? "unknown"}`;
  const now = Date.now();
  const row = await env.DB.prepare("SELECT n, until FROM attempts WHERE key = ?")
    .bind(key)
    .first<{ n: number; until: number }>();
  if (row && row.until > now && row.n >= max) throw rateLimited(row.until);
  await env.DB.prepare(
    `INSERT INTO attempts (key, n, until) VALUES (?, 1, ?)
     ON CONFLICT(key) DO UPDATE SET n = CASE WHEN until > ? THEN n + 1 ELSE 1 END,
       until = CASE WHEN until > ? THEN until ELSE ? END`,
  )
    .bind(key, now + 3_600_000, now, now, now + 3_600_000)
    .run();
}

async function keep(env: Env, kind: string, body: unknown): Promise<number> {
  const result = await env.DB.prepare("INSERT INTO reports (kind, at, body) VALUES (?, ?, ?)")
    .bind(kind, new Date().toISOString(), JSON.stringify(body))
    .run();
  return result.meta.last_row_id;
}

/** The crash screen's and the settings page's bug report: text fields and diagnostics, no attachments. */
export async function bugReport(request: Request, env: Env): Promise<Response> {
  await limited(env, request, "report", 20);
  const declared = Number(request.headers.get("Content-Length") ?? 0);
  if (declared > 16 * 1024 * 1024) throw new HttpError(413, "too_large");
  let form: FormData;
  try {
    form = await request.formData();
  } catch {
    throw new HttpError(422, "validation", "invalid");
  }
  const fields: Record<string, string> = {};
  const attachments: string[] = [];
  for (const [name, value] of form.entries()) {
    if (typeof value === "string") {
      fields[name] = value.slice(0, name === "diagnostics" ? DIAGNOSTICS_LIMIT : TEXT_LIMIT);
    } else {
      attachments.push(String(value.name).slice(0, 120));
    }
  }
  if (!fields.summary?.trim()) throw new HttpError(422, "validation", "invalid");
  const id = await keep(env, "bug", { ...fields, attachments });
  return json({ id }, 201);
}

/** The build rating from the update screen: a number and the build it is about. */
export async function feedback(request: Request, env: Env): Promise<Response> {
  await limited(env, request, "feedback", 20);
  const body = await readJson(request, 2048);
  const rating = Number(body.rating);
  if (!Number.isFinite(rating) || rating < 0 || rating > 10)
    throw new HttpError(422, "validation", "invalid");
  await keep(env, "feedback", {
    version: String(body.version ?? "").slice(0, 40),
    build: String(body.build ?? "").slice(0, 80),
    rating,
    beta: body.beta === true,
  });
  return json({ ok: true }, 201);
}
