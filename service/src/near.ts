import { type Found, type Question, lookUp } from "./title-lookups";
import { type Env, HttpError, json } from "./util";

/**
 * The part of the title service that runs beside TMDB: a Worker of its own (near/wrangler.toml),
 * placed on the American east coast. A title takes several calls, each waiting for the one before.
 * From Delhi one takes a second, from there 25 ms, so the way over is made once instead.
 *
 * It has no address anybody could ask, only the service's binding, and no keys: those come along.
 */
export default {
  async fetch(request: Request): Promise<Response> {
    try {
      const { question, keys, ms } = await request.json<Asked>();
      return json({ found: await lookUp(keys as Env, question, Date.now() + ms) });
    } catch (e) {
      return e instanceof HttpError ? e.toResponse() : json({ error: "server_error" }, 500);
    }
  },
} satisfies ExportedHandler;

type Keys = Pick<Env, "TMDB_KEY" | "TVDB_KEY" | "TEST_UPSTREAM">;
type Asked = { question: Question; keys: Keys; ms: number };

/** Looks it up over there, or from here when that Worker isn't there or breaks. */
export async function ask(env: Env, question: Question, until: number): Promise<Found> {
  if (!env.NEAR) return lookUp(env, question, until);
  const { TMDB_KEY, TVDB_KEY, TEST_UPSTREAM } = env;
  const asked: Asked = {
    question,
    keys: { TMDB_KEY, TVDB_KEY, TEST_UPSTREAM },
    ms: until - Date.now(),
  };
  const answer = await env.NEAR.fetch("https://near/", {
    method: "POST",
    body: JSON.stringify(asked),
  })
    .then(async (r) => ({ status: r.status, body: await r.json<Said>() }))
    .catch(() => null);
  if (answer?.status === 200 && answer.body.found !== undefined) return answer.body.found;
  // TMDB or TheTVDB failed it: they would fail this one too.
  if (answer?.status === 502 || answer?.status === 503)
    throw new HttpError(answer.status, answer.body.error ?? "titles_unavailable");
  return lookUp(env, question, until);
}

type Said = { found?: Found; error?: string };
