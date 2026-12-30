// The title service (src/titles.ts) and the job that makes its lists. This file plays TMDB and
// TheTVDB itself on STUB_PORT, as test/outbound.mjs does. Local only.
import { spawn } from "node:child_process";
import { createServer } from "node:http";

const B = process.env.BASE ?? "http://127.0.0.1:8788";
const PORT = Number(process.env.STUB_PORT ?? 8804);
const ADMIN_KEY = process.env.ADMIN_KEY;
let failed = 0;
const ok = (name, cond, got) => {
  if (!cond) failed += 1;
  console.log(cond ? "PASS" : "FAIL", name, cond ? "" : JSON.stringify(got)?.slice(0, 600));
};
const same = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// ------------------------------------------------------------------ the other servers
const film = (id, more = {}) => ({
  id,
  title: `Film ${id}`,
  overview: "Words",
  poster_path: `/p${id}.jpg`,
  backdrop_path: `/b${id}.jpg`,
  release_date: "2020-05-06",
  runtime: 100,
  genres: [{ id: 878 }, { id: 10751 }],
  imdb_id: `tt${1_000_000 + id}`,
  credits: {
    cast: ["A", "B", "C", "D", "E"].map((name) => ({ name })),
    crew: [
      { name: "Dora", job: "Director", department: "Directing" },
      { name: "Will", job: "Screenplay", department: "Writing" },
    ],
  },
  images: {
    logos: [
      { file_path: "/none.png", iso_639_1: null, vote_average: 9 },
      { file_path: "/en.svg", iso_639_1: "en", vote_average: 9 },
      { file_path: "/en.png", iso_639_1: "en", vote_average: 1 },
    ],
  },
  videos: {
    results: [
      { site: "YouTube", type: "Teaser", key: "no" },
      { site: "YouTube", type: "Trailer", key: "fan", name: "Fan" },
      { site: "YouTube", type: "Trailer", key: "yes", name: "Official", official: true },
    ],
  },
  ...more,
});
const show = (id, tvdb, more = {}) => ({
  id,
  name: `Show ${id}`,
  overview: "Words",
  poster_path: `/p${id}.jpg`,
  first_air_date: "2008-01-20",
  last_air_date: "2013-09-29",
  status: "Ended",
  episode_run_time: [],
  last_episode_to_air: { runtime: 49 },
  genres: [{ id: 10765 }],
  created_by: [{ name: "Vince" }],
  external_ids: { imdb_id: `tt${2_000_000 + id}`, tvdb_id: tvdb },
  ...more,
});
const seen = [];
let broken = null;
/** Calls whose connection is dropped, and how often each. */
let dropped = null;
const drops = new Map();
function tmdb(path, q) {
  if (broken?.test(path)) return [500, {}];
  let m;
  if ((m = /^\/find\/tt(\d+)$/.exec(path))) {
    const n = Number(m[1]);
    if (n === 9_999_999) return [200, { movie_results: [], tv_results: [] }];
    return n > 2_000_000
      ? [200, { movie_results: [], tv_results: [show(n - 2_000_000, 1)] }]
      : [200, { movie_results: [film(n - 1_000_000)], tv_results: [] }];
  }
  if ((m = /^\/movie\/(\d+)$/.exec(path))) return [200, film(Number(m[1]))];
  if (/^\/(movie|tv)\/\d+\/images$/.test(path)) return [200, film(1).images];
  if ((m = /^\/movie\/(\d+)\/external_ids$/.exec(path)))
    return [200, { imdb_id: m[1] === "3" ? null : `tt${1_000_000 + Number(m[1])}` }];
  if ((m = /^\/tv\/(\d+)$/.exec(path))) {
    const n = Number(m[1]);
    if (n === 6) return [200, show(6, null)];
    if (n === 7) return [200, show(7, 107, { status: "Returning Series" })];
    return [200, show(n, 100 + n)];
  }
  if (path === "/search/movie")
    return [
      200,
      {
        results: [1, 2, 3].map((id) => ({
          ...film(id),
          genres: undefined,
          imdb_id: undefined,
          credits: undefined,
          images: undefined,
          genre_ids: [878],
        })),
      },
    ];
  if (path === "/search/keyword")
    return [
      200,
      {
        results:
          q.get("query") === "sports"
            ? []
            : [
                { id: 1, name: `${q.get("query")} film` },
                { id: 2, name: q.get("query") },
              ],
      },
    ];
  if (path === "/trending/tv/week") {
    const of = (id, more) => ({
      id,
      vote_count: 500,
      first_air_date: "2020-01-01",
      genre_ids: [18],
      ...more,
    });
    const week = [
      of(77),
      of(78, { vote_count: 5 }),
      of(79, { genre_ids: [10767] }),
      of(80, { first_air_date: "2999-01-01" }),
      of(3),
    ];
    return [200, { results: q.get("page") === "1" ? week : [] }];
  }
  if (path === "/discover/movie" || path === "/discover/tv") {
    const at = (Number(q.get("page")) - 1) * 20;
    // 130 titles in every list.
    const ids = Array.from({ length: 20 }, (_, i) => at + i + 1).filter((n) => n <= 130);
    return [200, { results: ids.map((id) => ({ id })) }];
  }
  return [404, {}];
}
const episode = (s, n, aired) => ({
  id: s * 100 + n,
  name: n === 2 ? null : `S${s} ${n}`,
  overview: "o",
  aired,
  image: n === 1 ? "/banners/x.jpg" : null,
  seasonNumber: s,
  number: n,
});
function tvdb(path, q) {
  if (path === "/login") return [200, { data: { token: "t" } }];
  if (path.includes("/extended"))
    return [200, { data: { airsTime: "21:00", originalCountry: "usa", averageRuntime: 47 } }];
  if (path.startsWith("/series/108/"))
    return q.get("page") === "1"
      ? [500, {}]
      : [200, { data: { episodes: [episode(1, 1, "2020-01-01")] }, links: { next: 1 } }];
  if (path.startsWith("/series/105/"))
    return q.get("page") === "1"
      ? [200, { data: { episodes: [episode(2, 1, "2013-09-29")] }, links: { next: null } }]
      : [
          200,
          {
            data: {
              episodes: [
                episode(0, 1, null),
                episode(1, 1, "2008-01-20"),
                episode(1, 2, "2008-01-27"),
              ],
            },
            links: { next: 1 },
          },
        ];
  return [200, { data: { episodes: [episode(1, 1, "2020-01-01")] }, links: { next: null } }];
}
const stub = createServer((req, res) => {
  const url = new URL(req.url, "http://x");
  const [, host, rest] = /^\/([^/]+)(\/.*)$/.exec(url.pathname) ?? [];
  seen.push(req.url.slice(1));
  req.resume();
  const path = rest?.replace(/^\/(3|v4)(?=\/)/, "");
  if (dropped?.path.test(path) && (drops.get(path) ?? 0) < dropped.times) {
    drops.set(path, (drops.get(path) ?? 0) + 1);
    return req.socket.destroy();
  }
  const [status, body] =
    host === "api.themoviedb.org"
      ? tmdb(path, url.searchParams)
      : host === "api4.thetvdb.com"
        ? tvdb(path, url.searchParams)
        : [404, {}];
  // Every call on its own connection: the runtime repeats one by itself when it finds a used one dead.
  res.writeHead(status, { "Content-Type": "application/json", Connection: "close" });
  res.end(JSON.stringify(body));
});
await new Promise((go) => stub.listen(PORT, "127.0.0.1", go));

const get = async (path) => {
  const r = await fetch(B + path, { redirect: "manual", signal: AbortSignal.timeout(30_000) });
  return { status: r.status, headers: r.headers, body: await r.json().catch(() => null) };
};

// ------------------------------------------------------------------ lists
let r = await get("/titles/catalog/movie/top.json");
ok("lists that were never made are a fault, not empty", r.status === 503, r);
r = await fetch(`${B}/admin/titles`, {
  method: "PUT",
  body: JSON.stringify({ lists: { "titles/movie/top/0": "[]" } }),
});
ok("only the job may send lists", r.status === 401 || r.status === 403, r.status);

const job = (env) =>
  new Promise((done) => {
    const p = spawn(
      process.execPath,
      [new URL("../scripts/refresh-titles.mjs", import.meta.url).pathname],
      {
        env: {
          ...process.env,
          BASE: B,
          ADMIN_KEY,
          TMDB_KEY: "secret-key",
          TMDB_BASE: `http://127.0.0.1:${PORT}/api.themoviedb.org/3`,
          PAGES: "2",
          ...env,
        },
      },
    );
    let out = "";
    p.stdout.on("data", (d) => (out += d));
    p.stderr.on("data", (d) => (out += d));
    p.on("close", (code) => done({ code, out }));
  });
let ran = await job({ LEAST: "500" });
ok(
  "a run that found too little sends nothing",
  ran.code !== 0 && /too little data/.test(ran.out),
  ran,
);
r = await get("/titles/catalog/movie/top.json");
ok("and the lists are as they were", r.status === 503, r);
ran = await job({});
ok(
  "the job makes the lists",
  ran.code === 0 && /nothing for movie Sport, series Sport/.test(ran.out),
  ran,
);

const first = await get("/titles/catalog/movie/top.json");
ok("a page has 100 titles", first.status === 200 && first.body.metas.length === 100, first.body);
const m = first.body?.metas?.[0] ?? {};
ok(
  "a title has what a card shows",
  m.id === "tt1000001" &&
    m.type === "movie" &&
    m.poster === "https://image.tmdb.org/t/p/w500/p1.jpg" &&
    m.logo === "https://image.tmdb.org/t/p/w500/en.png" &&
    m.releaseInfo === "2020" &&
    same(m.genres, ["Sci-Fi", "Family", "Biography"]),
  m,
);
r = await get("/titles/catalog/series/top.json");
ok(
  "the week's shows come first, but for little known, talk and coming ones, and none twice",
  same(
    r.body?.metas?.slice(0, 5).map((x) => x.id),
    [77, 3, 1, 2, 4].map((n) => `tt${2_000_000 + n}`),
  ) && new Set(r.body.metas.map((x) => x.id)).size === 100,
  r.body?.metas?.slice(0, 5).map((x) => x.id),
);
r = await get("/titles/catalog/movie/top/skip=100.json");
ok(
  "the last page has the rest",
  r.body?.metas?.length === 30 && r.body.metas[0].id === "tt1000101",
  r.body?.metas?.length,
);
r = await get("/titles/catalog/movie/top/skip=200.json");
ok("after it the list ends", r.status === 200 && r.body.metas.length === 0, r);
r = await get("/titles/catalog/movie/top/skip=90.json");
ok(
  "a page may begin anywhere",
  r.body?.metas?.length === 40 && r.body.metas[0].id === "tt1000091",
  r.body?.metas?.length,
);
r = await get("/titles/catalog/series/top/genre=Horror&skip=100.json");
ok(
  "a genre TMDB lacks goes by keyword, and its titles are of it",
  r.body?.metas?.length === 30 && r.body.metas[0].genres.includes("Horror"),
  r.body?.metas?.[0],
);
r = await get("/titles/catalog/movie/top/genre=Sci-Fi.json");
ok("a genre's list", r.status === 200 && r.body.metas.length === 100, r.status);
r = await get("/titles/catalog/movie/top/genre=Polka.json");
ok("an unknown genre is empty", r.status === 200 && r.body.metas.length === 0, r);

// ------------------------------------------------------------------ search
r = await get(
  "/titles/catalog/movie/top/search=" + encodeURIComponent("fast & furious = 9") + ".json",
);
ok(
  "a search has only titles IMDb knows",
  same(
    r.body?.metas?.map((x) => x.id),
    ["tt1000001", "tt1000002"],
  ),
  r,
);
ok(
  "its words arrive whole",
  seen.some(
    (s) =>
      s.includes("/search/movie") &&
      new URL("http://x/" + s).searchParams.get("query") === "fast & furious = 9",
  ),
  null,
);
ok(
  "a hit has its year and genres",
  r.body?.metas?.[0]?.releaseInfo === "2020" && same(r.body.metas[0].genres, ["Sci-Fi"]),
  r.body?.metas?.[0],
);

dropped = { path: /external_ids$/, times: 1 };
r = await get("/titles/catalog/movie/top/search=dropped.json");
ok(
  "a connection dropped once doesn't spoil a search",
  r.status === 200 && r.body.metas.length === 2 && drops.size === 3,
  r,
);
dropped = { path: /external_ids$/, times: 99 };
drops.clear();
r = await get("/titles/catalog/movie/top/search=gone.json");
ok(
  "one that keeps dropping is an error, tried no more than twice",
  r.status === 502 && Math.max(...drops.values()) === 2,
  { r, drops: [...drops] },
);
dropped = null;

// ------------------------------------------------------------------ a title
r = await get("/titles/meta/movie/tt1000004.json");
const f = r.body?.meta ?? {};
ok(
  "a film's page",
  f.name === "Film 4" &&
    f.runtime === "100 min" &&
    same(f.cast, ["A", "B", "C", "D"]) &&
    same(f.director, ["Dora"]) &&
    same(f.writer, ["Will"]) &&
    f.behaviorHints?.defaultVideoId === "tt1000004" &&
    same(f.videos, []),
  r,
);
ok(
  "its trailers, the official one first",
  same(
    f.trailerStreams?.map((t) => t.ytId),
    ["yes", "fan"],
  ),
  f.trailerStreams,
);
r = await get("/titles/meta/series/tt2000005.json");
const s = r.body?.meta ?? {};
ok(
  "a show's page",
  s.releaseInfo === "2008–2013" &&
    s.runtime === "47 min" &&
    same(s.genres, ["Sci-Fi", "Fantasy"]) &&
    same(s.writer, ["Vince"]),
  r,
);
ok(
  "all its episodes by TheTVDB's numbers",
  same(
    s.videos?.map((v) => v.id),
    ["tt2000005:0:1", "tt2000005:1:1", "tt2000005:1:2", "tt2000005:2:1"],
  ),
  s.videos,
);
ok(
  "an episode is out in its country's evening",
  s.videos?.[1]?.released === "2008-01-21T05:00:00.000Z" && s.videos[0].released === undefined,
  s.videos?.[1],
);
ok(
  "an episode without a name or picture",
  s.videos?.[2]?.name === "Episode 2" &&
    s.videos[2].thumbnail === undefined &&
    s.videos[1].thumbnail === "https://artworks.thetvdb.com/banners/x.jpg",
  s.videos,
);
r = await get("/titles/meta/series/tt2000007.json");
ok("a show that goes on", r.body?.meta?.releaseInfo === "2008–", r.body?.meta?.releaseInfo);
r = await get("/titles/meta/series/tt2000006.json");
ok("a show TheTVDB lacks is left to Cinemeta", r.status === 200 && r.body.meta === null, r);
r = await get("/titles/meta/series/tt2000008.json");
ok("half its episodes is an error, not a page", r.status === 502, r);
r = await get("/titles/meta/movie/tt9999999.json");
ok("a title TMDB lacks", r.status === 200 && r.body.meta === null, r);
r = await get("/titles/meta/series/tt1000004.json");
ok("a film is no show", r.status === 200 && r.body.meta === null, r);
broken = /./;
r = await get("/titles/meta/movie/tt1000050.json");
ok(
  "TMDB is down: an error the apps take to Cinemeta",
  r.status === 502 && r.body.error === "titles_unavailable",
  r,
);
broken = null;
r = await get("/titles/meta/movie/tt1000050.json");
ok("and it isn't remembered", r.status === 200 && r.body.meta?.name === "Film 50", r);

// ------------------------------------------------------------------ pictures
for (const [kind, to] of [
  ["poster", "w500/p9.jpg"],
  ["background", "w1280/b9.jpg"],
  ["logo", "w500/en.png"],
]) {
  r = await get(`/titles/art/${kind}/tt1000009`);
  ok(
    `${kind} leads to TMDB's`,
    r.status === 302 && r.headers.get("location") === `https://image.tmdb.org/t/p/${to}`,
    r,
  );
}
r = await get("/titles/art/poster/tt9999999");
ok("no picture", r.status === 404, r);
for (const path of [
  "/titles/meta/movie/tt12.json",
  "/titles/meta/movie/nm0000001.json",
  "/titles/art/face/tt1000009",
  "/titles/x",
]) {
  r = await get(path);
  ok(`${path} is nothing`, r.status === 404, r.status);
}
// Without the Worker beside TMDB (src/near.ts) the service looks titles up itself.
const alone = await fetch(`${process.env.BASE_ALONE}/titles/meta/series/tt2000005.json`);
ok(
  "the same page without the Worker near TMDB",
  same(await alone.json(), (await get("/titles/meta/series/tt2000005.json")).body),
  alone.status,
);

ok(
  "no answer holds the key",
  !(await (await fetch(`${B}/titles/meta/movie/tt1000004.json`)).text()).includes("secret-key"),
  null,
);

stub.close();
console.log(failed ? `${failed} failed` : "all passed");
process.exit(failed ? 1 : 0);
