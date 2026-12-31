import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test, { mock } from "node:test";
import ts from "typescript";
import { HARBOR_API_BASE as SERVICE, HARBOR_TITLES_BASE as NEAR } from "@/lib/config/endpoints";
import { onRequest } from "../service/pages/forward";

type Endpoints = Record<"HARBOR_API_BASE" | "HARBOR_TITLES_BASE" | "HARBOR_TVDB_BASE", string>;
type NearService = typeof import("@/lib/near-service");
type Answer = () => Promise<Response>;

function compile(path: string, change = (source: string) => source): string {
  const source = change(readFileSync(new URL(`../src/lib/${path}`, import.meta.url), "utf8"));
  return ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
  }).outputText;
}

function endpointsFor(env: Record<string, string>): Endpoints {
  const code = compile("config/endpoints.ts", (s) =>
    s.replaceAll("import.meta.env", JSON.stringify(env)),
  );
  const exports = {} as Endpoints;
  new Function("exports", code)(exports);
  return exports;
}

const json =
  (body: unknown, status = 200): Answer =>
  async () =>
    new Response(JSON.stringify(body), { status });
const text =
  (words: string, status: number): Answer =>
  async () =>
    new Response(words, { status });
const away: Answer = () => Promise.reject(new TypeError("away"));

/** `load` gives a module of the app that asks through this one's near service. */
function fresh(near: Answer, own: Answer = json("own"), env: Record<string, string> = {}) {
  const asked: { url: string; init?: RequestInit }[] = [];
  const answers = { near, own };
  const safeFetch = (url: string, init?: RequestInit) => {
    asked.push({ url, init });
    return url.startsWith(NEAR) ? answers.near() : answers.own();
  };
  const service = {} as NearService;
  const mocks: Record<string, unknown> = {
    "@/lib/config/endpoints": endpointsFor(env),
    "@/lib/safe-fetch": { safeFetch },
  };
  new Function("require", "exports", compile("near-service.ts"))(
    (id: string) => mocks[id],
    service,
  );
  const load = (path: string, more: Record<string, unknown> = {}) => {
    const exports: Record<string, (...args: unknown[]) => Promise<unknown>> = {};
    const known: Record<string, unknown> = {
      ...mocks,
      "@/lib/near-service": service,
      "./near-service": service,
      "./safe-fetch": { safeFetch },
      "@/lib/metadata-policy": { addonOnlyMetadata: () => false },
      "@/lib/cache": {
        lruSet: (map: Map<unknown, unknown>, k: unknown, v: unknown) => map.set(k, v),
      },
      "./anime-mapping": {},
      ...more,
    };
    new Function("require", "exports", "fetch", compile(path))(
      (id: string) => {
        assert.ok(id in known, `Unexpected dependency: ${id}`);
        return known[id];
      },
      exports,
      safeFetch,
    );
    return exports;
  };
  const urls = () => asked.map(({ url }) => url);
  return { ask: service.askHarbor, load, asked, answers, urls };
}

const RATING = "/api/imdb/title/tt0111161";
const SEARCH = "/api/tvdb/v4/search?query=wire&type=list&limit=10";

/** One of each kind the app asks. */
const PUBLIC = [
  "/titles/meta/movie/tt0111161.json",
  "/rank/manifest.json",
  "/rank/tmdb-acting-all.json",
  "/rank/trending-directing-in.json",
  RATING,
  "/api/imdb/episodes/tt0903747",
  "/api/imdb/parental/tt0111161",
  "/api/tvdb/images?series=81189&type=default",
  "/api/tvdb/images?imdb=tt0903747&type=dvd",
  "/api/tvdb/artwork?series=81189",
  "/api/tvdb/artwork?imdb=tt0903747",
  "/api/tvdb/v4/search/remoteid/tt0903747",
  "/api/tvdb/v4/series/81189/extended",
  "/api/tvdb/v4/series/81189/extended?meta=translations&short=false",
  "/api/tvdb/v4/series/81189/extended?short=true",
  "/api/tvdb/v4/series/81189/extended?short=true&overviewLang=eng",
  "/api/tvdb/v4/movies/190/extended",
  "/api/tvdb/v4/seasons/30272/extended",
  "/api/tvdb/v4/lists/1/extended",
  "/api/tvdb/v4/series/81189/episodes/default?page=0",
  "/api/tvdb/v4/series/81189/episodes/absolute/eng?page=12",
  "/api/tvdb/v4/series/81189/episodes/default?season=1",
  "/api/tvdb/v4/seasons/30272/translations/eng",
];
const OWN_ONLY = [
  SEARCH,
  "/api/tvdb/images?series=81189&type=tvdbabsolute",
  "/api/tvdb/v4/series/81189/episodes/default?season=1&language=eng",
  "/api/simkl/ratings?ids=1",
  "/themes/api/me",
  "/themes/api/social/me/profile",
  "/sync/v1/profile",
];

test("the near door is asked first, and alone when it answers", async () => {
  for (const path of PUBLIC) {
    const s = fresh(json("near"));
    assert.equal(await (await s.ask(path)).json(), "near");
    assert.deepEqual(s.urls(), [`${NEAR}${path}`]);
  }
});

test("everything else goes straight to the service", async () => {
  for (const path of OWN_ONLY) {
    const s = fresh(json("near"));
    assert.equal(await (await s.ask(path)).json(), "own");
    assert.deepEqual(s.urls(), [`${SERVICE}${path}`]);
  }
});

test("the near door really passes on what is asked there, and only that", async () => {
  Object.assign(globalThis, {
    caches: { default: { match: async () => undefined, put: async () => {} } },
  });
  const status = async (path: string) => {
    const env = { SERVICE: { fetch: async () => new Response("{}") } };
    const request = new Request(`${NEAR}${path}`);
    return (await onRequest({ request, env, waitUntil: () => {} })).status;
  };
  for (const path of PUBLIC) assert.equal(await status(path), 200, path);
  for (const path of OWN_ONLY) assert.equal(await status(path), 404, path);
});

test("a shut near door is answered for by the service, and passed by for ten minutes", async () => {
  mock.timers.enable({ apis: ["Date"], now: 1_000_000 });
  try {
    for (const shut of [
      text("Not passed on", 404),
      text("The service can't be reached", 503),
      text("<html>", 200),
      away,
    ]) {
      const s = fresh(shut);
      assert.equal(await (await s.ask(RATING)).json(), "own");
      await s.ask("/rank/manifest.json");
      assert.deepEqual(s.urls(), [
        `${NEAR}${RATING}`,
        `${SERVICE}${RATING}`,
        `${SERVICE}/rank/manifest.json`,
      ]);
      mock.timers.tick(10 * 60_000);
      await s.ask(RATING);
      assert.equal(s.urls()[3], `${NEAR}${RATING}`);
    }
  } finally {
    mock.timers.reset();
  }
});

test("a device without a connection doesn't shut the near door", async () => {
  const s = fresh(away, away);
  await assert.rejects(s.ask(RATING));
  s.answers.near = json("near");
  assert.equal(await (await s.ask(RATING)).json(), "near");
});

test("a silent near door is given up in time", async () => {
  mock.timers.enable({ apis: ["setTimeout"] });
  try {
    for (const [path, wait] of [
      [RATING, 3_000],
      ["/api/tvdb/artwork?series=1", 6_000],
    ] as const) {
      const s = fresh(() => new Promise(() => {}));
      const answer = s.ask(path);
      mock.timers.tick(wait - 1);
      await new Promise((r) => setImmediate(r));
      assert.equal(s.asked.length, 1);
      mock.timers.tick(1);
      assert.equal(await (await answer).json(), "own");
      assert.equal(s.asked[0].init?.signal?.aborted, true);
    }
  } finally {
    mock.timers.reset();
  }
});

test("the service's own word through the near door is final", async () => {
  for (const status of [404, 502]) {
    const s = fresh(json({ error: "not_found" }, status));
    const answer = await s.ask(RATING);
    assert.deepEqual([answer.ok, answer.status], [false, status]);
    assert.equal(s.asked.length, 1);
  }
});

test("a setup with another service never asks the near door", async () => {
  const other = "https://other.invalid";
  for (const path of PUBLIC) {
    const s = fresh(json("near"), json("own"), { VITE_HARBOR_API_BASE: other });
    await s.ask(path);
    assert.deepEqual(s.urls(), [`${other}${path}`]);
  }
  const s = fresh(json("near"), json("own"), { VITE_HARBOR_TVDB_BASE: other });
  await s.ask("/api/tvdb/artwork?series=1");
  await s.ask(RATING);
  assert.deepEqual(s.urls(), [`${other}/api/tvdb/artwork?series=1`, `${NEAR}${RATING}`]);
});

test("the callers ask near without a word of who asks, and search at the service", async () => {
  const s = fresh(json({ data: null }), json({ data: [] }));
  const imdb = s.load("providers/harbor-imdb.ts", {
    "@/lib/maintenance": { registerEvictable: () => {} },
    "@/lib/title-service": {},
    "@/lib/providers/csm": {},
  });
  const rank = s.load("harbor-rank.ts", {
    "@/lib/idb-cache": { evictLocalPrefix: () => {}, idbCacheGet: async () => null },
  });
  const collections = s.load("providers/tvdb-collections.ts");
  await rank.fetchRankManifest();
  await imdb.harborImdbTitle("tt0111161");
  await imdb.harborImdbEpisodes("tt0903747");
  await s.load("providers/tvdb-proxy.ts").fetchTvdbArtwork({ series: 81189 });
  await s.load("providers/tvdb-cast.ts").fetchTvdbCast({ imdb: "tt0903747", type: "series" });
  await collections.fetchTvdbCollection(1);
  await collections.searchTvdbCollections("wire");
  assert.deepEqual(s.urls(), [
    `${NEAR}/rank/manifest.json`,
    `${NEAR}${RATING}`,
    `${NEAR}/api/imdb/episodes/tt0903747`,
    `${NEAR}/api/tvdb/artwork?series=81189`,
    `${NEAR}/api/tvdb/v4/search/remoteid/tt0903747`,
    `${NEAR}/api/tvdb/v4/lists/1/extended`,
    `${SERVICE}${SEARCH}`,
  ]);
  for (const { init } of s.asked) assert.equal(init?.headers, undefined);
});
