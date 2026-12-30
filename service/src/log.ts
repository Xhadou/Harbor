import { WorkerEntrypoint, exports, waitUntil } from "cloudflare:workers";

/**
 * The service's log: one JSON object a line, kept seven days by Workers Logs (wrangler.toml).
 *
 * Never call `console` anywhere else. Cloudflare stores every console line together with the URL
 * of the request it was written in, also with `invocation_logs = false`, and paths here hold
 * usernames and ids. So a line is handed to `LogSink`, a call into this same Worker that has no
 * URL of its own, and is written there. A line that can't be handed over is dropped, never
 * written in place.
 *
 * What a line may hold: route templates, never paths; no name, id, token, body, address or query.
 */
type Level = "info" | "error";
type Fields = Record<string, string | number>;

/** Must stay exported from index.ts, which is what makes it callable. Not reachable from outside. */
export class LogSink extends WorkerEntrypoint {
  write(level: Level, line: string): void {
    if (level === "error") console.error(line);
    else console.log(line);
  }
}

/** Writes one line after the answer is on its way. Never throws: a lost line breaks no request. */
export function log(level: Level, fields: Fields): void {
  try {
    const sink = (exports as unknown as { LogSink: Service<LogSink> }).LogSink;
    waitUntil(sink.write(level, JSON.stringify(fields)).catch(() => {}));
  } catch {
    /* dropped */
  }
}

// ------------------------------------------------------------------ routes

const FIXED = new Set([
  "/",
  "/health",
  "/announcements.json",
  "/curated-logos.json",
  "/admin/imdb",
  "/admin/rankings",
  "/admin/titles",
  "/admin/reports",
  "/admin/cleanup",
  "/admin/profile",
  "/admin/blocked",
  "/api/imdb/status",
  "/api/simkl/ratings",
  "/api/tvdb/images",
  "/api/tvdb/artwork",
  "/v1/reports",
  "/v1/feedback",
  "/identity/api/register",
  "/identity/api/login",
  "/identity/api/recover",
  "/identity/api/token/refresh",
  "/identity/api/session",
  "/identity/api/me",
  "/auth/register",
  "/auth/login",
  "/auth/recover",
  "/auth/logout",
  "/auth/change-password",
  "/auth/delete-account",
  "/sync/v1/state",
  "/sync/v1/push",
  "/tv",
  "/tv/handover",
  "/tv/oauth/mal/start",
  "/tv/oauth/mal/callback",
  "/tv/oauth/anilist/start",
  "/tv/oauth/anilist/callback",
  "/social/me/profile",
  "/social/me/notifications",
  "/social/me/notifications/read",
  "/social/me/poll",
  "/social/u/me/stats",
  "/social/activity",
  "/social/profile/avatar",
  "/social/profile/avatar/remove",
  "/social/friends",
  "/social/friends/pending",
  "/social/friends/request",
  "/social/friends/remove",
  "/social/collections/send",
  "/social/report",
  "/social/users/search",
]);

/** Paths with something in them that must not be logged. `$1` is only ever one of the words listed. */
const TEMPLATES: Array<[RegExp, string]> = [
  [/^\/api\/tvdb\/v4\/.+$/, "/api/tvdb/v4/*"],
  [/^\/rank\/[^/]+$/, "/rank/:list"],
  [/^\/titles\/(catalog|meta|art)\/.+$/, "/titles/$1/*"],
  [/^\/api\/imdb\/(title|episodes|parental)\/[^/]+$/, "/api/imdb/$1/:id"],
  [/^\/tv\/handover\/[^/]+$/, "/tv/handover/:id"],
  [/^\/tv\/handover\/[^/]+\/answer$/, "/tv/handover/:id/answer"],
  [/^\/social\/avatar\/[^/]+$/, "/social/avatar/:name"],
  [/^\/social\/u\/[^/]+$/, "/social/u/:name"],
  [/^\/social\/u\/[^/]+\/(activity|friends|badges|comments)$/, "/social/u/:name/$1"],
  [/^\/social\/friends\/[^/]+\/(accept|decline)$/, "/social/friends/:id/$1"],
  [/^\/social\/collections\/share\/[^/]+$/, "/social/collections/share/:id"],
  [/^\/social\/collections\/share\/[^/]+\/discard$/, "/social/collections/share/:id/discard"],
];

/** The route a request went to, read the way index.ts reads it; "other" when it is not listed. */
function routeOf(request: Request): string {
  const path =
    new URL(request.url).pathname.replace(/^\/themes\/api(?=\/)/, "").replace(/\/+$/, "") || "/";
  if (FIXED.has(path)) return path;
  for (const [shape, template] of TEMPLATES)
    if (shape.test(path)) return path.replace(shape, template);
  return "other";
}

const METHODS = new Set(["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS", "HEAD"]);

function methodOf(request: Request): string {
  return METHODS.has(request.method) ? request.method : "other";
}

// ------------------------------------------------------------------ lines

/** The `error` of a failed answer. Only a code: an answer passed on from elsewhere may hold prose. */
async function codeOf(response: Response): Promise<string | null> {
  const body = (await response.json().catch(() => null)) as { error?: unknown } | null;
  const code = body?.error;
  return typeof code === "string" && /^[a-z][a-z_-]{0,39}$/.test(code) ? code : null;
}

/**
 * The line every request gets. `started` is `Date.now()` from before the work. A deployed
 * Worker's clock stands still while it computes and catches up at the next database or network
 * answer, so `ms` is the time up to the last of those: work after it is missing, and a route
 * that waits for nothing reads 0.
 */
export function logRequest(request: Request, response: Response, started: number): void {
  try {
    const ms = Date.now() - started;
    const { status } = response;
    const fields: Fields = {
      event: "request",
      route: routeOf(request),
      method: methodOf(request),
      status,
      ms,
    };
    const isJson = response.headers.get("Content-Type")?.startsWith("application/json");
    if (status < 400 || !isJson) return log("info", fields);
    waitUntil(
      codeOf(response.clone()).then((code) => log("info", code ? { ...fields, code } : fields)),
    );
  } catch {
    /* dropped */
  }
}

/**
 * An error's message without what it may quote: `JSON.parse` repeats a piece of the text it was
 * given, a failed fetch names its address, and anything long with a digit in it may be an id.
 */
function scrub(message: string): string {
  return message
    .replace(/[a-z][a-z0-9+.-]*:\/\/\S+/gi, "<url>")
    .replace(/"[^"]*"?/g, "<text>")
    .replace(/(?=[\w-]*\d)[\w-]{10,}/g, "<id>")
    .slice(0, 300);
}

/** An error nothing expected; `where` is the request it happened in, or the job's name. */
export function logError(error: unknown, where: Request | string): void {
  try {
    const known = error instanceof Error;
    log("error", {
      event: "error",
      route: typeof where === "string" ? where : routeOf(where),
      name: known ? error.name : typeof error,
      message: known ? scrub(error.message) : "",
      // The frames only: a stack starts by repeating the message.
      stack: known
        ? (error.stack ?? "")
            .split("\n")
            .filter((line) => /^\s+at /.test(line))
            .slice(0, 12)
            .join("\n")
        : "",
    });
  } catch {
    /* dropped */
  }
}
