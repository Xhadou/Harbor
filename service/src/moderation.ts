import { type Env, HttpError, json, readJson, sameText } from "./util";

/**
 * Names and profile text are checked against a short built-in list; more words are added with
 * PUT /admin/blocked (no deploy). Matching ignores case, look-alike digits and separators.
 * `words` only match a whole part of a name, so ordinary words that contain them stay allowed.
 */
const STEMS = [
  "nigg", "fagg", "tranny", "retard", "rapist", "hitler", "fuck", "shit", "bitch", "whore", "pussy",
  "porn", "cumshot", "paedo", "kkk",
];
const WORDS = [
  "ass", "sex", "cum", "tit", "tits", "anal", "fag", "milf", "cunt", "dick", "cock", "rape", "rapes",
  "pedo", "nazi", "kike", "chink", "spic", "slut",
];
/** Names that would pass for the service or its people. */
const RESERVED = [
  "admin", "administrator", "moderator", "mod", "staff", "support", "harbor", "harborapp", "official",
  "system", "root", "owner", "security", "help", "stremio", "xhadou", "me", "null", "undefined", "anonymous",
];

const LOOKALIKE: Record<string, string> = { "0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "8": "b", "@": "a", "$": "s", "!": "i" };

function squash(text: string): string {
  return [...text.toLowerCase()].map((c) => LOOKALIKE[c] ?? c).join("").replace(/[^a-z]/g, "");
}

function parts(text: string): string[] {
  return text
    .toLowerCase()
    .split(/[^a-z0-9@$!]+|(?<=[a-z])(?=\d)|(?<=\d)(?=[a-z])/)
    .filter(Boolean)
    .map((p) => [...p].map((c) => LOOKALIKE[c] ?? c).join("").replace(/[^a-z]/g, ""));
}

export async function extraTerms(env: Env): Promise<string[]> {
  const { results } = await env.DB.prepare("SELECT term FROM blocked_terms").all<{ term: string }>();
  return results.map((r) => r.term);
}

export function isBlocked(text: string, extra: string[] = []): boolean {
  const flat = squash(text);
  if (!flat) return false;
  if ([...STEMS, ...extra].some((s) => flat.includes(s))) return true;
  // A whole name written with digits ("a55") is one part for this purpose, as well as its pieces.
  const set = new Set([...parts(text), flat]);
  return WORDS.some((w) => set.has(w));
}

/** Words that make a name that also has "harbor" in it look like the service's own staff. */
const ROLES = ["admin", "mod", "staff", "support", "official", "team", "help", "security", "dev", "service"];

export function isReserved(name: string): boolean {
  const flat = squash(name);
  if (flat.includes("harbor") && ROLES.some((r) => flat.includes(r))) return true;
  return RESERVED.includes(flat) || RESERVED.some((r) => r.length >= 5 && flat.startsWith(r) && flat.length <= r.length + 3);
}

/** A name that may not be registered. Throws the error the apps show for an invalid name. */
export async function checkUsername(env: Env, name: string): Promise<void> {
  // "reserved" and "profanity" are the reasons the apps already show a translated message for.
  if (isReserved(name)) throw new HttpError(422, "validation", "reserved");
  if (isBlocked(name, await extraTerms(env))) throw new HttpError(422, "validation", "profanity");
}

/** Profile text (display name, line, description, location, pronouns). */
export async function checkText(env: Env, ...texts: string[]): Promise<void> {
  const extra = await extraTerms(env);
  for (const text of texts) if (text && isBlocked(text, extra)) throw new HttpError(422, "blocked_text");
}

export async function adminOnly(request: Request, env: Env): Promise<void> {
  const given = (request.headers.get("Authorization") ?? "").replace(/^Bearer /, "");
  if (!env.ADMIN_KEY || !sameText(given, env.ADMIN_KEY)) throw new HttpError(401, "unauthorized");
}

export async function setBlocked(request: Request, env: Env): Promise<Response> {
  await adminOnly(request, env);
  const body = await readJson(request, 8 * 1024);
  const add = Array.isArray(body.add) ? body.add : [];
  const remove = Array.isArray(body.remove) ? body.remove : [];
  const clean = (list: unknown[]) => list.filter((t): t is string => typeof t === "string").map(squash).filter((t) => t.length >= 3 && t.length <= 32).slice(0, 100);
  await env.DB.batch([
    ...clean(add).map((t) => env.DB.prepare("INSERT OR IGNORE INTO blocked_terms (term) VALUES (?)").bind(t)),
    ...clean(remove).map((t) => env.DB.prepare("DELETE FROM blocked_terms WHERE term = ?").bind(t)),
  ]);
  return json({ ok: true, terms: (await extraTerms(env)).length });
}
