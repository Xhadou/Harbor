import {
  accountOf,
  changePassword,
  deleteAccount,
  login,
  logout,
  me,
  recover,
  refresh,
  register,
  sessionForDevice,
} from "./auth";
import { listReports, moderate } from "./admin";
import { cleanup, runCleanup } from "./cleanup";
import { content } from "./content";
import { handover } from "./handover";
import { bugReport, feedback } from "./reports";
import { rankFile, uploadRankings, uploadTitles } from "./rankings";
import { ratings } from "./simkl";
import { imdb, uploadImdb } from "./imdb";
import { limitLookups } from "./limits";
import { log, logError, logRequest } from "./log";
import { setBlocked } from "./moderation";
import { social } from "./social";
import { push, state } from "./sync";
import { titles } from "./titles";
import { artwork, images, passthrough } from "./tvdb";
import { CORS, type Env, HttpError, countQueries, json } from "./util";

export { LogSink } from "./log";

/**
 * Harbor's own service: accounts, the sync documents, and what the apps ask a server for.
 * The apps use the paths the Harbor community service used (`/themes/api/...`), so they only
 * needed a new address; both spellings below reach the same code.
 */
export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    const started = Date.now();
    const counted = env.COUNT_QUERIES === "1" ? countQueries(env) : null;
    const res = await handle(request, counted?.env ?? env);
    logRequest(request, res, started);
    if (!counted) return res;
    const out = new Response(res.body, res);
    out.headers.set("X-Harbor-Queries", String(counted.count()));
    return out;
  },
  /** Runs daily (see wrangler.toml): old profile reports and spent rate-limit counters go. */
  async scheduled(_event: ScheduledController, env: Env, ctx: ExecutionContext): Promise<void> {
    ctx.waitUntil(
      cleanup(env).then(
        (r) => log("info", { event: "cleanup", ...r }),
        (e) => {
          logError(e, "cleanup");
          throw e;
        },
      ),
    );
  },
} satisfies ExportedHandler<Env>;

async function handle(request: Request, env: Env): Promise<Response> {
  if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS });
  const url = new URL(request.url);
  const path = url.pathname.replace(/^\/themes\/api(?=\/)/, "").replace(/\/+$/, "") || "/";
  const post = request.method === "POST";
  try {
    if (path === "/health") return json({ ok: true });
    await limitLookups(request, env, path);
    const file = request.method === "GET" ? content(path) : null;
    if (file) return file;
    if (request.method === "GET" && path.startsWith("/api/tvdb/v4/"))
      return await passthrough(request, env, path.slice("/api/tvdb/v4/".length));
    if (request.method === "PUT" && path === "/admin/imdb") return await uploadImdb(request, env);
    if (request.method === "PUT" && path === "/admin/rankings")
      return await uploadRankings(request, env);
    if (request.method === "PUT" && path === "/admin/titles")
      return await uploadTitles(request, env);
    if (request.method === "GET" && path.startsWith("/titles/"))
      return await titles(request, env, path);
    if (request.method === "GET" && path.startsWith("/rank/")) return await rankFile(env, path);
    if (request.method === "GET" && path === "/admin/reports")
      return await listReports(request, env);
    if (post && path === "/admin/cleanup") return await runCleanup(request, env);
    if (post && path === "/admin/profile") return await moderate(request, env);
    if (request.method === "PUT" && path === "/admin/blocked")
      return await setBlocked(request, env);
    if (request.method === "GET" && path.startsWith("/api/imdb/")) return await imdb(env, path);
    if (request.method === "GET" && path === "/api/simkl/ratings")
      return await ratings(request, env);
    if (request.method === "GET" && path === "/api/tvdb/images") return await images(request, env);
    if (request.method === "GET" && path === "/api/tvdb/artwork")
      return await artwork(request, env);
    if (post && path === "/v1/reports") return await bugReport(request, env);
    if (post && path === "/v1/feedback") return await feedback(request, env);
    if (post && (path === "/identity/api/register" || path === "/auth/register"))
      return await register(request, env);
    if (post && (path === "/identity/api/login" || path === "/auth/login"))
      return await login(request, env);
    if (post && (path === "/identity/api/recover" || path === "/auth/recover"))
      return await recover(request, env);
    if (post && path === "/identity/api/token/refresh") return await refresh(request, env);
    if (post && path === "/identity/api/session") return await sessionForDevice(request, env);
    if (post && path === "/auth/logout") return await logout(request, env);
    if (post && path === "/auth/change-password") return await changePassword(request, env);
    if (post && path === "/auth/delete-account") return await deleteAccount(request, env);
    if (request.method === "GET" && path === "/identity/api/me") return await me(request, env);
    if (request.method === "GET" && path === "/sync/v1/state")
      return await state(env, await accountOf(request, env));
    if (post && path === "/sync/v1/push")
      return await push(request, env, await accountOf(request, env));
    const tv = await handover(request, env, path);
    if (tv) return tv;
    const found = await social(request, env, path);
    if (found) return found;
    return json({ error: "not_found" }, 404);
  } catch (e) {
    if (e instanceof HttpError) return e.toResponse();
    logError(e, request);
    return json({ error: "server_error" }, 500);
  }
}
