// What the service answers when TheTVDB, Simkl or MyAnimeList hangs (src/outbound.ts), and what the
// phone page shows when this service or AniList does. Local only. This file is the other servers: it
// listens on STUB_PORT (8803) and never lets a call through to the real ones.
//
// Run against `npx wrangler dev --port 8788 --var TOKEN_KEY:local-test-key --var TVDB_KEY:test
// --var MAL_CLIENT_ID:test-client --var TEST_UPSTREAM:http://127.0.0.1:8803` after
// `npx wrangler d1 execute harbor-service --local --file schema.sql` (see README.md).
// Start the server and its database afresh each time: it keeps TheTVDB's token and its answers.
//
// Optional switches (the checks behind them print SKIP when they are off):
//   Start the server with `--var COUNT_QUERIES:1` (the exact value 1) to check query budgets.
//   LOCAL_DB_DIR=<the --persist-to directory>   uses up the day's Simkl lookups in the database.
import { execFileSync } from "node:child_process";
import { createServer } from "node:http";

const B = process.env.BASE ?? "http://127.0.0.1:8788";
const STUB_PORT = Number(process.env.STUB_PORT ?? 8803);
let failed = 0;
const ok = (name, cond, got) => {
  if (!cond) failed += 1;
  console.log(cond ? "PASS" : "FAIL", name, cond ? "" : JSON.stringify(got));
};

// ------------------------------------------------------------------ the other servers
const HANG = Symbol("never answers");
const HALF = Symbol("starts an answer and never ends it");
/** What a call gets, by the start of its "<host><path>"; the longest that fits. */
const answers = new Map();
const seen = [];
const asked = (start) => seen.filter((s) => s.startsWith(start)).length;
const stub = createServer((req, res) => {
  const at = req.url.slice(1);
  seen.push(at);
  req.resume();
  const start = [...answers.keys()]
    .filter((k) => at.startsWith(k))
    .sort((a, b) => b.length - a.length)[0];
  const { status = 200, headers = {}, body = {}, wait = 0 } = answers.get(start) ?? { status: 404 };
  if (body === HANG) return;
  setTimeout(() => {
    res.writeHead(status, { "Content-Type": "application/json", ...headers });
    if (body === HALF) res.write('{"data":');
    else res.end(typeof body === "string" ? body : JSON.stringify(body));
  }, wait);
});
await new Promise((go) => stub.listen(STUB_PORT, "127.0.0.1", go));

const get = async (path) => {
  const began = performance.now();
  const r = await fetch(B + path, { redirect: "manual", signal: AbortSignal.timeout(40_000) });
  const text = await r.text();
  let body = text;
  try {
    body = JSON.parse(text);
  } catch {
    /* a page */
  }
  return { status: r.status, body, headers: r.headers, took: (performance.now() - began) / 1000 };
};
const queries = (r) => Number(r.headers.get("x-harbor-queries"));
const DB_DIR = process.env.LOCAL_DB_DIR;
const sql = (command) => {
  const args = ["d1", "execute", "harbor-service", "--local", "--persist-to", DB_DIR];
  const cwd = new URL("..", import.meta.url).pathname;
  const out = execFileSync("npx", ["wrangler", ...args, "--json", "--command", command], { cwd });
  return JSON.parse(out)[0].results;
};
const between = (r, from, to) => r.took > from - 0.5 && r.took < to + 1.5;
const down = (r) => r.status === 502 && r.body.error === "tvdb_unavailable";

// ------------------------------------------------------------------ TheTVDB
const TVDB = "api4.thetvdb.com/v4";
const page = (next) => ({
  data: { episodes: [{ seasonNumber: 1, number: 1, image: "https://pictures.example/1.jpg" }] },
  links: { next },
});
const tvdb = async () => {
  answers.set(`${TVDB}/login`, { body: HANG });
  let r = await get("/api/tvdb/v4/series/1");
  ok("TheTVDB's sign-in hangs: 502 in 8 s", down(r) && between(r, 8, 8), r);

  answers.set(`${TVDB}/login`, { body: { data: { token: "t" } } });
  answers.set(`${TVDB}/series/2`, { body: HANG });
  answers.set(`${TVDB}/series/3`, { body: HALF });
  answers.set(`${TVDB}/series/4/episodes`, { body: page(1), wait: 3000 });
  answers.set(`${TVDB}/series/5`, { status: 401, wait: 7000 });
  answers.set(`${TVDB}/series/6`, { body: "<html>" });
  const [whole, half, pages, again, broken] = await Promise.all([
    get("/api/tvdb/v4/series/2"),
    get("/api/tvdb/v4/series/3"),
    get("/api/tvdb/images?series=4"),
    get("/api/tvdb/v4/series/5"),
    get("/api/tvdb/v4/series/6"),
  ]);
  ok("a read hangs: 502 in 8 s", down(whole) && between(whole, 8, 8), whole);
  ok("a read stops half way: 502 in 8 s", down(half) && between(half, 8, 8), half);
  ok(
    "six slow pages of pictures: those it has after 12 s",
    pages.status === 200 && !!pages.body.images.s1e1 && between(pages, 12, 12),
    pages,
  );
  ok(
    "a slow read that has to sign in again: 502 in 12 s",
    down(again) && between(again, 12, 12),
    again,
  );
  ok("an answer that isn't JSON: 502", down(broken), broken);

  answers.set(`${TVDB}/series/3`, { body: { data: { id: 3 } } });
  answers.set(`${TVDB}/series/4/episodes`, {
    body: { data: { episodes: [{ seasonNumber: 1, number: 2, image: "x" }] }, links: {} },
  });
  r = await get("/api/tvdb/v4/series/3");
  ok("the half answer was not kept", r.status === 200 && r.body.data?.id === 3, r);
  r = await get("/api/tvdb/images?series=4");
  ok("nor the pictures it had so far", r.status === 200 && r.body.images?.s1e2 === "x", r);

  // An error is not an answer; a 404 is.
  answers.set(`${TVDB}/series/7/episodes/default?page=0`, { body: page(1) });
  answers.set(`${TVDB}/series/7/episodes/default?page=1`, { status: 500 });
  r = await get("/api/tvdb/images?series=7");
  ok("an error on a later page: the pictures so far", r.status === 200 && r.body.images.s1e1, r);
  answers.set(`${TVDB}/series/7/episodes/default?page=1`, {
    body: { data: { episodes: [{ seasonNumber: 1, number: 2, image: "x" }] }, links: {} },
  });
  r = await get("/api/tvdb/images?series=7");
  ok("which are not kept as all of them", r.body.images?.s1e1 && r.body.images.s1e2 === "x", r);

  const art = { data: { artworks: [{ type: 3, image: "b" }] } };
  const found = { data: [{ series: { id: 8 } }] };
  const errors = [
    ["an error on the first page", "/images?series=8", "series/8/episodes", page(null), "images"],
    ["an error for the artwork", "/artwork?series=8", "series/8/artworks", art, "backgrounds"],
    ["an error for an IMDb id", "/artwork?imdb=tt0000008", "search/remoteid", found, "backgrounds"],
  ];
  for (const [name, path, upstream, body, part] of errors)
    for (const status of [500, 429]) {
      const at = `/api/tvdb${path}${path.includes("?") ? "&" : "?"}n=${status}`;
      answers.set(`${TVDB}/${upstream}`, { status });
      const first = await get(at);
      answers.set(`${TVDB}/${upstream}`, { body });
      const next = await get(at);
      const full = next.status === 200 && Object.keys(next.body[part]).length > 0;
      ok(`${name} (${status}): 502, not kept`, down(first) && full, { first, next });
    }
  const nothing = [
    ["no such show", "/images?series=9", "series/9/episodes", "images"],
    ["a show without artwork", "/artwork?series=9", "series/9/artworks", "backgrounds"],
    ["an IMDb id it doesn't know", "/images?imdb=tt0000009", "search/remoteid/tt0000009", "images"],
  ];
  for (const [name, path, upstream, part] of nothing) {
    answers.set(`${TVDB}/${upstream}`, { status: 404 });
    r = await get(`/api/tvdb${path}`);
    const n = asked(`${TVDB}/${upstream}`);
    await get(`/api/tvdb${path}`);
    const empty = r.status === 200 && Object.keys(r.body[part]).length === 0;
    ok(`${name}: empty, and kept`, empty && asked(`${TVDB}/${upstream}`) === n && n === 1, r);
  }
};

// ------------------------------------------------------------------ Simkl
const SIMKL = "api.simkl.com";
const goesTo = (n) => ({ status: 302, headers: { Location: `https://simkl.com/movies/${n}/x` } });
const simkl = async () => {
  const redirect = `${SIMKL}/redirect`;
  // Every title's redirect has the same start, so each step has its own answer for all of them.
  answers.set(redirect, { body: HANG });
  let r = await get("/api/simkl/ratings?ids=imdb:tt0000001,imdb:tt0000002,imdb:tt0000003");
  ok(
    "Simkl hangs: no scores, in 5 s for all the titles",
    r.status === 200 && r.body.ratings["imdb:tt0000001"] === null && between(r, 5, 5),
    r,
  );
  ok("the other titles were not tried", asked(redirect) === 1, asked(redirect));

  const steps = [
    ["the score's own page hangs", 1, { body: HANG }],
    ["it stops half way", 2, { body: HALF }],
    ["it answers 500", 3, { status: 500 }],
    ["it limits the app", 4, { status: 429 }],
    ["it answers something that isn't JSON", 5, { body: "<html>" }],
  ];
  for (const [name, n, broken] of steps) {
    answers.set(redirect, goesTo(n));
    answers.set(`${SIMKL}/movies/${n}`, broken);
    const spec = `imdb:tt000000${n}`;
    r = await get(`/api/simkl/ratings?ids=${spec}`);
    const none = r.status === 200 && r.body.ratings[spec] === null && r.took < 6.5;
    answers.set(`${SIMKL}/movies/${n}`, { body: { ratings: { simkl: { rating: 7.5 } } } });
    const next = await get(`/api/simkl/ratings?ids=${spec}`);
    ok(`${name}: no score, and not kept as one`, none && next.body.ratings[spec]?.rating === 7.5, {
      first: r,
      next,
    });
  }
  answers.set(redirect, { status: 503 });
  await get("/api/simkl/ratings?ids=imdb:tt0000006");
  answers.set(redirect, goesTo(1));
  r = await get("/api/simkl/ratings?ids=imdb:tt0000006");
  ok("nor is a failed redirect", r.body.ratings["imdb:tt0000006"]?.rating === 7.5, r);

  answers.set(redirect, goesTo(8));
  answers.set(`${SIMKL}/movies/8`, { body: { ratings: {} } });
  answers.set(`${SIMKL}/movies/9`, { status: 404 });
  await get("/api/simkl/ratings?ids=imdb:tt0000008");
  answers.set(redirect, goesTo(9));
  await get("/api/simkl/ratings?ids=imdb:tt0000009");
  const before = asked(SIMKL);
  await get("/api/simkl/ratings?ids=imdb:tt0000008,imdb:tt0000009");
  ok("a title without a score is still kept as one", asked(SIMKL) === before, seen.slice(before));
};

/** Last of Simkl's, because it uses up the day. */
const simklDay = async () => {
  const redirect = `${SIMKL}/redirect`;
  answers.set(redirect, goesTo(1));
  const ids = (from, n) => Array.from({ length: n }, (_, i) => `imdb:tt${1000000 + from + i}`);
  const batch = [...ids(0, 119), "imdb:tt0000001"];
  let before = asked(redirect);
  let r = await get(`/api/simkl/ratings?ids=${batch}`);
  ok(
    "120 titles at once are answered, the last one from what is kept",
    r.status === 200 &&
      Object.keys(r.body.ratings).length === 120 &&
      r.body.ratings["imdb:tt0000001"]?.rating === 7.5,
    [r.status, r.body],
  );
  ok("six of them are looked up", asked(redirect) - before === 6, asked(redirect) - before);
  const counted = r.headers.has("x-harbor-queries");
  if (counted) ok("in 13 queries", queries(r) === 13, queries(r));
  else console.log("SKIP query budgets (start the server with --var COUNT_QUERIES:1)");

  if (!DB_DIR) return console.log("SKIP a day's lookups used up (set LOCAL_DB_DIR)");
  sql("UPDATE attempts SET n = 395 WHERE key LIKE 'simkl:%'");
  before = asked(redirect);
  await Promise.all(
    Array.from({ length: 12 }, (_, i) => get(`/api/simkl/ratings?ids=${ids(200 + i * 3, 3)}`)),
  );
  ok(
    "5 lookups left and 36 wanted at the same time: 5 are made",
    asked(redirect) - before === 5,
    asked(redirect) - before,
  );
  before = asked(redirect);
  r = await get(`/api/simkl/ratings?ids=${[...ids(400, 119), "imdb:tt0000001"]}`);
  ok(
    "none left: what is kept is still answered, and nothing is looked up",
    r.status === 200 &&
      r.body.ratings["imdb:tt0000001"]?.rating === 7.5 &&
      r.body.ratings["imdb:tt1000400"] === null &&
      asked(redirect) === before,
    [r.status, r.body],
  );
  if (counted) ok("in 2 queries", queries(r) === 2, queries(r));
  const [row] = sql("SELECT n FROM attempts WHERE key LIKE 'simkl:%'");
  ok("the day's count stops at 400", row.n === 400, row);
};

// ------------------------------------------------------------------ MyAnimeList
const signIn = async () => {
  const ask = JSON.stringify({ kind: "signin", title: "MyAnimeList", hint: "x", service: "mal" });
  const r = await fetch(`${B}/tv/handover`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ pub: "p", ask, mac: "m" }),
  });
  const { id } = await r.json();
  const back = async () => {
    const start = await get(`/tv/oauth/mal/start?h=${id}`);
    const state = new URL(start.headers.get("location")).searchParams.get("state");
    const path = `/tv/oauth/mal/callback?state=${state}&code=once`;
    return { path, ...(await get(path)) };
  };
  return { id, back };
};
const mal = async () => {
  const token = "myanimelist.net/v1/oauth2/token";
  answers.set(token, { body: HANG });
  answers.set("api.myanimelist.net/v2/users/@me", { body: HANG });
  const tv = await signIn();
  let r = await tv.back();
  ok(
    "MyAnimeList's exchange hangs: the page says it didn't sign them in, in 20 s",
    r.status === 200 &&
      r.body.includes(`"id":"${tv.id}"`) &&
      r.body.includes('"error":"refused"') &&
      between(r, 20, 20),
    [r.status, r.took],
  );
  ok("the code was sent once", asked(token) === 1, asked(token));
  r = await get(r.path);
  ok("reloading that page doesn't send it again", asked(token) === 1, asked(token));

  answers.set(token, { body: { access_token: "a", refresh_token: "r", expires_in: 60 } });
  r = await tv.back();
  ok(
    "trying again from the same code on the TV works, and a name that hangs doesn't undo it",
    r.body.includes('"access_token":"a"') &&
      r.body.includes('"username":"unknown"') &&
      between(r, 8, 8),
    [r.status, r.took],
  );
};

// ------------------------------------------------------------------ the phone page
/** Runs the page's own script where no fetch ever answers; `shown` is its text a while later. */
const phonePage = async (address, saved) => {
  const { body } = await get("/tv");
  const script = /<script nonce="[^"]+">([\s\S]*)<\/script>/.exec(body)[1];
  const node = () => ({
    kids: [],
    classList: { add() {}, remove() {} },
    addEventListener() {},
    append(...k) {
      this.kids.push(...k);
    },
    replaceChildren(...k) {
      this.kids = k;
    },
    focus() {},
  });
  const text = (n) =>
    typeof n === "string" ? n : [n.textContent ?? "", ...n.kids.map(text)].join(" ");
  const main = node();
  const waits = [];
  const fakes = {
    document: { getElementById: (i) => (i === "main" ? main : null), createElement: node },
    location: new URL(address, "http://tv.test"),
    history: { replaceState() {} },
    sessionStorage: { getItem: () => saved ?? null, setItem() {}, removeItem() {} },
    fetch: (_, init) =>
      new Promise((_, no) => {
        init.signal?.addEventListener("abort", () => no(new Error("aborted")));
      }),
    setTimeout: (f, ms) => {
      waits.push(ms);
      return setTimeout(f, ms / 100);
    },
  };
  new Function(...Object.keys(fakes), script)(...Object.values(fakes));
  await new Promise((go) => setTimeout(go, 500));
  return { shown: text(main), waits };
};
const phone = async () => {
  let r = await phonePage("/tv#ABCDEFGHJK.ABCDEFGH");
  ok(
    "the phone can't reach this service: it says so and offers another try, in 15 s",
    r.shown.includes("can't be reached") && r.shown.includes("Try again") && r.waits[0] === 15000,
    r,
  );
  r = await phonePage(
    "/tv/oauth/anilist/callback#access_token=t",
    JSON.stringify({ id: "ABCDEFGHJK", code: "ABCDEFGH" }),
  );
  ok(
    "AniList doesn't give the name: the page says so, in 15 s",
    r.shown.includes("AniList didn't answer") && r.waits[0] === 15000,
    r,
  );
};

await Promise.all([tvdb(), simkl(), mal(), phone()]);
await simklDay();
console.log(failed ? `${failed} FAILED` : "all passed");
process.exit(failed ? 1 : 0);
