import type { Env } from "./util";

/**
 * Everything kept for an account, and the account itself, as one batch: all of it goes or none.
 * Its owner (auth.ts `deleteAccount`) and the operator (admin.ts) remove the same things.
 */
export function accountRemoval(env: Env, id: string): D1PreparedStatement[] {
  return [
    env.DB.prepare("DELETE FROM docs WHERE account = ?").bind(id),
    env.DB.prepare("DELETE FROM changes WHERE account = ?").bind(id),
    env.DB.prepare("DELETE FROM sessions WHERE account = ?").bind(id),
    env.DB.prepare("DELETE FROM profiles WHERE account = ?").bind(id),
    env.DB.prepare("DELETE FROM activity WHERE account = ?").bind(id),
    env.DB.prepare("DELETE FROM friends WHERE a = ? OR b = ?").bind(id, id),
    env.DB.prepare("DELETE FROM shares WHERE sender = ? OR recipient = ?").bind(id, id),
    env.DB.prepare("DELETE FROM notifications WHERE account = ? OR actor = ?").bind(id, id),
    env.DB.prepare("DELETE FROM moderation WHERE account = ?").bind(id),
    env.DB.prepare("DELETE FROM users WHERE id = ?").bind(id),
  ];
}

/**
 * The profile reports an account is part of. One about it holds a copy of what its page said, so
 * it goes; one it sent stays for the operator, without saying who sent it.
 */
export function reportRemoval(env: Env, id: string, handle: string): D1PreparedStatement[] {
  return [
    env.DB.prepare(
      "DELETE FROM reports WHERE kind = 'profile' AND json_extract(body, '$.handle') = ?",
    ).bind(handle),
    env.DB.prepare(
      "UPDATE reports SET body = json_set(body, '$.reporter', NULL, '$.key', NULL) WHERE kind = 'profile' AND json_extract(body, '$.reporter') = ?",
    ).bind(id),
  ];
}
