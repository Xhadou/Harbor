import { adminOnly } from "./moderation";
import { type Env, HttpError, json, randomToken, readJson } from "./util";

/** What the operator does about a reported profile. Every call needs the admin key. */

export async function listReports(request: Request, env: Env): Promise<Response> {
  await adminOnly(request, env);
  const status = new URL(request.url).searchParams.get("status") ?? "open";
  const { results } = await env.DB.prepare(
    "SELECT id, at, body FROM reports WHERE kind = 'profile' AND json_extract(body, '$.status') = ? ORDER BY id DESC LIMIT 100",
  )
    .bind(status)
    .all<{ id: number; at: string; body: string }>();
  return json({ reports: results.map((r) => ({ id: r.id, at: r.at, ...JSON.parse(r.body) })) });
}

async function notify(env: Env, account: string, title: string): Promise<void> {
  await env.DB.prepare("INSERT INTO notifications (id, account, type, actor, entity_id, title, at) VALUES (?, ?, 'moderation', NULL, NULL, ?, ?)")
    .bind(randomToken(12), account, title, Date.now())
    .run();
}

async function closeReports(env: Env, handle: string, status: string): Promise<void> {
  await env.DB.prepare(
    "UPDATE reports SET body = json_set(body, '$.status', ?) WHERE kind = 'profile' AND json_extract(body, '$.handle') = ? AND json_extract(body, '$.status') = 'open'",
  )
    .bind(status, handle)
    .run();
}

export async function moderate(request: Request, env: Env): Promise<Response> {
  await adminOnly(request, env);
  const body = await readJson(request, 4 * 1024);
  const handle = typeof body.handle === "string" ? body.handle.trim().toLowerCase() : "";
  const action = typeof body.action === "string" ? body.action : "";
  const user = await env.DB.prepare("SELECT id, username_key FROM users WHERE username_key = ?").bind(handle).first<{ id: string; username_key: string }>();
  if (!user) throw new HttpError(404, "not_found");
  const id = user.id;
  const note = typeof body.note === "string" ? body.note.slice(0, 200) : null;

  if (action === "dismiss") {
    await closeReports(env, handle, "dismissed");
    return json({ ok: true });
  }
  if (action === "hide" || action === "unhide") {
    if (action === "hide") {
      await env.DB.prepare("INSERT INTO moderation (account, hidden, note, at) VALUES (?, 1, ?, ?) ON CONFLICT(account) DO UPDATE SET hidden = 1, note = excluded.note, at = excluded.at")
        .bind(id, note, Date.now())
        .run();
      await notify(env, id, "Your profile is hidden because of a report. It stays hidden until it is reviewed.");
    } else {
      await env.DB.prepare("DELETE FROM moderation WHERE account = ?").bind(id).run();
    }
    await closeReports(env, handle, "done");
    return json({ ok: true });
  }
  if (action === "reset") {
    await env.DB.batch([
      env.DB.prepare("UPDATE profiles SET alias = NULL, slogan = NULL, description = NULL, location = NULL, pronouns = NULL, avatar = NULL, avatar_at = 0, watching = NULL, watching_at = 0 WHERE account = ?").bind(id),
      env.DB.prepare("DELETE FROM activity WHERE account = ?").bind(id),
    ]);
    await notify(env, id, "Parts of your profile were cleared because they broke the rules.");
    await closeReports(env, handle, "done");
    return json({ ok: true });
  }
  if (action === "rename") {
    const next = `user${randomToken(4).replace(/[^a-z0-9]/gi, "").toLowerCase().slice(0, 6)}`;
    await env.DB.prepare("UPDATE users SET username = ?, username_key = ? WHERE id = ?").bind(next, next, id).run();
    await env.DB.prepare("UPDATE profiles SET alias = NULL WHERE account = ?").bind(id).run();
    await notify(env, id, `Your username was changed to ${next} because it broke the rules. Sign in with the new name.`);
    await closeReports(env, handle, "done");
    return json({ ok: true, username: next });
  }
  if (action === "delete") {
    await env.DB.batch([
      env.DB.prepare("DELETE FROM docs WHERE account = ?").bind(id),
      env.DB.prepare("DELETE FROM sessions WHERE account = ?").bind(id),
      env.DB.prepare("DELETE FROM profiles WHERE account = ?").bind(id),
      env.DB.prepare("DELETE FROM activity WHERE account = ?").bind(id),
      env.DB.prepare("DELETE FROM friends WHERE a = ? OR b = ?").bind(id, id),
      env.DB.prepare("DELETE FROM shares WHERE sender = ? OR recipient = ?").bind(id, id),
      env.DB.prepare("DELETE FROM notifications WHERE account = ? OR actor = ?").bind(id, id),
      env.DB.prepare("DELETE FROM moderation WHERE account = ?").bind(id),
      env.DB.prepare("DELETE FROM users WHERE id = ?").bind(id),
    ]);
    await closeReports(env, handle, "done");
    return json({ ok: true });
  }
  throw new HttpError(400, "validation");
}
