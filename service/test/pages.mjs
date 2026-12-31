// The forwarder at pages.dev (pages/functions/titles/), with a cache and a service of its own.
import { onRequest } from "../pages/functions/titles/[[path]].ts";

let failed = 0;
const ok = (name, cond, got) => {
  if (!cond) failed += 1;
  console.log(cond ? "PASS" : "FAIL", name, cond ? "" : JSON.stringify(got)?.slice(0, 600));
};

const HOUR = 3600_000;
let now = 1_800_000_000_000;
Date.now = () => now;
const held = new Map();
globalThis.caches = {
  default: {
    match: async (key) => held.get(key.url)?.clone(),
    put: async (key, answer) => void held.set(key.url, answer),
  },
};
const asked = [];
let service = () => json({ meta: { name: "One" } });
const json = (body, rule = "public, max-age=21600", status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { "Cache-Control": rule, "Access-Control-Allow-Origin": "*" },
  });
const FILM = "/titles/meta/movie/tt1000001.json";
const get = async (path = FILM, init = {}) => {
  const work = [];
  const before = asked.length;
  const r = await onRequest({
    request: new Request("https://harbor-titles.pages.dev" + path, init),
    env: {
      SERVICE: {
        fetch: async (request) => {
          asked.push(request);
          return service();
        },
      },
    },
    waitUntil: (p) => work.push(p),
  });
  const body = await r.text();
  await Promise.all(work);
  return { status: r.status, headers: r.headers, body, asked: asked.length - before };
};

let r = await get(FILM, { headers: { "CF-Connecting-IP": "1.2.3.4", Authorization: "Bearer x" } });
ok("a new title is asked for", r.asked === 1 && r.body.includes("One"), r);
ok(
  "nothing goes along but the sender's address, by which the service counts",
  asked[0].headers.get("CF-Connecting-IP") === "1.2.3.4" && [...asked[0].headers].length === 1,
  [...asked[0].headers],
);
now += HOUR;
r = await get(FILM + "?a=1");
ok("then it is kept, whatever is put behind it", r.asked === 0 && r.body.includes("One"), r);
ok(
  "an app may keep it for the time that is left",
  r.headers.get("Cache-Control") === "public, max-age=18000",
  r.headers.get("Cache-Control"),
);
ok(
  "any page may read it, and it doesn't say how it is kept",
  r.headers.get("Access-Control-Allow-Origin") === "*" &&
    !r.headers.has("x-made") &&
    !r.headers.has("x-keep"),
  [...r.headers],
);

service = () => json({ meta: { name: "Two" } });
now += 6 * HOUR;
r = await get();
ok(
  "a late one is given at once, for a minute, and a new one fetched behind it",
  r.asked === 1 &&
    r.body.includes("One") &&
    r.headers.get("Cache-Control") === "public, max-age=60",
  r,
);
r = await get();
ok("which the next one gets", r.asked === 0 && r.body.includes("Two"), r);
service = () => {
  throw new Error("gone");
};
now += 7 * HOUR;
r = await get();
ok("with the service gone the late one stands", r.status === 200 && r.body.includes("Two"), r);
r = await get();
ok("and it is tried again", r.asked === 1 && r.body.includes("Two"), r);

r = await get("/titles/meta/movie/tt2.json");
ok(
  "with nothing kept the app hears it, not in JSON",
  r.status === 503 && !r.body.startsWith("{") && r.headers.get("Cache-Control") === "no-store",
  r,
);
for (const [name, answer] of [
  ["an error", () => json({ error: "titles_unavailable" }, "no-store", 502)],
  ["an error with a wrong rule", () => json({ error: "x" }, "public, max-age=60", 500)],
  ["what is somebody's own", () => json({ me: 1 }, "private, max-age=60")],
  ["what has no rule", () => new Response("{}")],
]) {
  service = answer;
  const path = `/titles/${encodeURIComponent(name)}`;
  const was = await get(path);
  r = await get(path);
  ok(
    `${name} arrives as it is and isn't kept`,
    r.asked === 1 && r.status === answer().status && was.body === r.body,
    r,
  );
}
service = () =>
  new Response(null, {
    status: 302,
    headers: { Location: "https://image.tmdb.org/p.jpg", "Cache-Control": "public, max-age=60" },
  });
await get("/titles/art/poster/tt1000001");
r = await get("/titles/art/poster/tt1000001");
ok(
  "a picture's address is kept, and not followed",
  r.asked === 0 &&
    r.status === 302 &&
    r.headers.get("location") === "https://image.tmdb.org/p.jpg" &&
    asked.at(-1).redirect === "manual",
  r,
);
r = await get(FILM, { method: "POST", body: "{}" });
ok("only reading is let through", r.status === 405 && r.asked === 0, r);

// The other public lookups.
service = () => json({ ok: 1 });
for (const path of [
  "/rank/manifest.json",
  "/api/imdb/title/tt0903747",
  "/api/imdb/episodes/tt0903747",
  "/api/tvdb/images?imdb=tt0903747&type=dvd",
  "/api/tvdb/artwork?series=81189",
  "/api/tvdb/v4/search/remoteid/tt0903747",
  "/api/tvdb/v4/series/81189/extended?short=true&overviewLang=hi",
  "/api/tvdb/v4/series/81189/episodes/official/eng?page=1",
  "/api/tvdb/v4/seasons/30272/translations/eng",
  "/api/tvdb/v4/lists/12/extended",
]) {
  const was = await get(path, {
    headers: { Authorization: "Bearer x", Cookie: "a=b", "CF-Connecting-IP": "1.2.3.4" },
  });
  const sent = [...asked.at(-1).headers];
  r = await get(path);
  ok(
    `${path} is passed, without a token or cookie, and kept`,
    was.asked === 1 && r.asked === 0 && sent.length === 1 && sent[0][0] === "cf-connecting-ip",
    { was: was.status, sent, again: r.asked },
  );
}
await get("/api/tvdb/images?type=dvd&imdb=tt0903747");
r = await get("/api/tvdb/images?imdb=tt0000001&type=dvd");
ok("parameters are part of what is kept", r.asked === 1, r);
r = await get("/api/tvdb/images?type=dvd&imdb=tt0903747");
ok("in any order", r.asked === 0, r);
for (const path of [
  "/identity/api/me",
  "/identity/api/token/refresh",
  "/themes/api/identity/api/me",
  "/sync/v1/state",
  "/social/friends",
  "/tv/handover/ABCDEFGH23",
  "/auth/login",
  "/admin/reports",
  "/api/simkl/ratings?ids=imdb%3Att0903747",
  "/api/imdb/status",
  "/api/tvdb/v4/search?query=x&type=list",
  "/api/tvdb/v4/login",
  "/api/tvdb/v4/series/81189/extended?apikey=x",
  "/api/tvdb/v4/series/81189/extended?short=true&short=false",
  "/api/tvdb/images?imdb=tt0903747&token=x",
  "/api/imdb/title/tt0903747?x=1",
  "/rank/%2e%2e/sync/v1/state",
]) {
  r = await get(path);
  ok(
    `${path} is refused`,
    r.status === 404 && r.asked === 0 && r.headers.get("Cache-Control") === "no-store",
    r.status,
  );
}
service = () => json({ images: {} }, "no-store");
await get("/api/tvdb/images?imdb=tt0000002");
r = await get("/api/tvdb/images?imdb=tt0000002");
ok("an answer that isn't whole is not kept", r.asked === 1, r);

console.log(failed ? `${failed} failed` : "all passed");
process.exit(failed ? 1 : 0);
