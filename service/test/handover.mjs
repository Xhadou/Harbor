// Protocol tests for a TV asking a phone (src/handover.ts). Local only: never point BASE at the
// production URL. Needs node 22.18+ (it reads the phone page's sealing from src/handover-page.ts).
//
// Run against `npx wrangler dev --port 8788 --var MAL_CLIENT_ID:test-client` after
// `npx wrangler d1 execute harbor-service --local --file schema.sql` (see README.md).
// Use a fresh local database each time: sessions are limited to 60 an hour per address.
//
// Optional switch: LOCAL_DB_DIR=<the --persist-to directory> ages a session past its ten
// minutes to check it ends; without it that check prints SKIP.
import { execFileSync } from "node:child_process";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { PHONE_CRYPTO } from "../src/handover-page.ts";

const B = process.env.BASE ?? "http://127.0.0.1:8788";
let failed = 0;
const ok = (name, cond, got) => {
  if (!cond) failed += 1;
  console.log(cond ? "PASS" : "FAIL", name, cond ? "" : JSON.stringify(got));
};
let opened = 0;
const call = async (path, body, headers = {}, method) => {
  const r = await fetch(B + path, {
    method: method ?? (body ? "POST" : "GET"),
    headers: { "Content-Type": "application/json", ...headers },
    body: body && JSON.stringify(body),
    redirect: "manual",
  });
  if (path === "/tv/handover" && r.status === 201) opened += 1;
  return [r.status, await r.json().catch(() => null)];
};
const page = async (path) => {
  const r = await fetch(B + path, { redirect: "manual" });
  return [r.status, await r.text(), r.headers];
};
const DB_DIR = process.env.LOCAL_DB_DIR;
const sql = (text) => {
  const file = join(mkdtempSync(join(tmpdir(), "harbor-seed-")), "seed.sql");
  writeFileSync(file, text);
  execFileSync(
    "npx",
    [
      "wrangler",
      "d1",
      "execute",
      "harbor-service",
      "--local",
      "--persist-to",
      DB_DIR,
      "--file",
      file,
    ],
    { cwd: new URL("..", import.meta.url).pathname, stdio: "pipe" },
  );
};

// The phone: the page's own script.
const phone = new Function(PHONE_CRYPTO + "; return { askMatches, sealAnswer };")();

// The TV, as PhoneHandover.kt does it.
const enc = new TextEncoder();
const b64 = (bytes) => btoa(String.fromCharCode(...bytes));
const unb64 = (text) => Uint8Array.from(atob(text), (c) => c.charCodeAt(0));
const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const randomCode = (n) =>
  [...crypto.getRandomValues(new Uint8Array(n))].map((b) => ALPHABET[b & 31]).join("");
const hkdf = async (secret, salt, info) => {
  const base = await crypto.subtle.importKey("raw", secret, "HKDF", false, ["deriveBits"]);
  return new Uint8Array(
    await crypto.subtle.deriveBits(
      { name: "HKDF", hash: "SHA-256", salt, info: enc.encode(info) },
      base,
      256,
    ),
  );
};
// The code is stretched before it keys the ask's mac: anyone holding the id can read the mac.
const stretch = async (code, pub) => {
  const base = await crypto.subtle.importKey("raw", enc.encode(code), "PBKDF2", false, [
    "deriveBits",
  ]);
  return new Uint8Array(
    await crypto.subtle.deriveBits(
      { name: "PBKDF2", hash: "SHA-256", salt: enc.encode(pub), iterations: 100000 },
      base,
      256,
    ),
  );
};
const macWith = async (raw, pub, askText) => {
  const macKey = await crypto.subtle.importKey(
    "raw",
    raw,
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  return b64(
    new Uint8Array(await crypto.subtle.sign("HMAC", macKey, enc.encode(`ask|${pub}|${askText}`))),
  );
};
const tv = async (ask) => {
  const code = randomCode(8);
  const pair = await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, false, [
    "deriveBits",
  ]);
  const pub = b64(new Uint8Array(await crypto.subtle.exportKey("raw", pair.publicKey)));
  const askText = JSON.stringify(ask);
  const mac = await macWith(
    await hkdf(await stretch(code, pub), enc.encode(pub), "harbor-handover-mac"),
    pub,
    askText,
  );
  return { code, pair, pub, body: { pub, ask: askText, mac } };
};
const tvOpens = async (t, id, sealed) => {
  try {
    const peer = await crypto.subtle.importKey(
      "raw",
      unb64(sealed.pub),
      { name: "ECDH", namedCurve: "P-256" },
      false,
      [],
    );
    const shared = new Uint8Array(
      await crypto.subtle.deriveBits({ name: "ECDH", public: peer }, t.pair.privateKey, 256),
    );
    const raw = await hkdf(
      shared,
      new Uint8Array([...enc.encode(id), ...enc.encode(t.code)]),
      "harbor-handover-key",
    );
    const key = await crypto.subtle.importKey("raw", raw, "AES-GCM", false, ["decrypt"]);
    const plain = await crypto.subtle.decrypt(
      {
        name: "AES-GCM",
        iv: unb64(sealed.iv),
        additionalData: enc.encode(`harbor-handover|${id}|${t.pub}|${sealed.pub}`),
      },
      key,
      unb64(sealed.ct),
    );
    return JSON.parse(new TextDecoder().decode(plain));
  } catch {
    return null;
  }
};

const textAsk = {
  kind: "text",
  title: "Add by address",
  hint: "Paste the addon's address.",
  fields: [{ key: "url", label: "Address", secret: false }],
};
let s, d;

// ------------------------------------------------------------------ the page
{
  const [status, html, headers] = await page("/tv");
  ok(
    "the phone page is served",
    status === 200 && headers.get("content-type").startsWith("text/html"),
    status,
  );
  ok(
    "it is never cached",
    headers.get("cache-control") === "no-store",
    headers.get("cache-control"),
  );
  const csp = headers.get("content-security-policy") ?? "";
  const nonce = /'nonce-([^']+)'/.exec(csp)?.[1];
  ok(
    "its script runs only with this answer's nonce",
    !!nonce && html.includes(`<script nonce="${nonce}">`),
    csp,
  );
  ok("it says the answer is sealed to the TV", html.includes("only your TV can open it"), "");
  ok("it carries the sealing the TV checks", html.includes("harbor-handover-key"), "");
  ok(
    "it stretches the code as the TV does",
    html.includes("PBKDF2") && html.includes("100000"),
    "",
  );
  ok(
    "it links an address in the help, opened apart from the page",
    html.includes('rel: "noopener"') && html.includes('target: "_blank"'),
    "",
  );
  ok(
    "it says what happens to a MyAnimeList sign-in",
    html.includes("passes it to this TV and keeps nothing"),
    "",
  );
  const [, again] = await page("/tv");
  ok("each answer has its own nonce", /nonce="([^"]+)"/.exec(again)[1] !== nonce, "");
}

// ------------------------------------------------------------------ a session
[s, d] = await call("/tv/handover", { pub: "x", ask: "{}", mac: "y" });
ok("an ask of no known shape is refused", s === 422, d);
{
  const bad = await tv({ kind: "signin", title: "Trakt", hint: "x", service: "trakt" });
  [s, d] = await call("/tv/handover", bad.body);
  ok("a sign-in to a service the page can't do is refused", s === 422, d);
}
const t = await tv(textAsk);
[s, d] = await call("/tv/handover", t.body);
ok(
  "a TV opens a session",
  s === 201 && /^[A-HJ-NP-Z2-9]{10}$/.test(d.id) && d.key && d.ttl === 600000,
  d,
);
const { id, key } = d;
ok("the TV's code is not in what it sent", !JSON.stringify(t.body).includes(t.code), "");
[s, d] = await call(`/tv/handover/${id}`);
ok(
  "the phone reads the ask",
  s === 200 && d.ask === t.body.ask && d.pub === t.pub && d.answer === null,
  d,
);
ok(
  "the ask is the TV's, by the code on its screen",
  await phone.askMatches(d.pub, d.ask, d.mac, t.code),
  "",
);
ok(
  "another code does not match it",
  !(await phone.askMatches(d.pub, d.ask, d.mac, randomCode(8))),
  "",
);
ok(
  "a mac keyed by the code unstretched does not match it",
  !(await phone.askMatches(
    d.pub,
    d.ask,
    await macWith(
      await hkdf(enc.encode(t.code), enc.encode(d.pub), "harbor-handover-mac"),
      d.pub,
      d.ask,
    ),
    t.code,
  )),
  "",
);
{
  const began = performance.now();
  await phone.askMatches(d.pub, d.ask, d.mac, t.code);
  console.log(`     the phone's check took ${Math.round(performance.now() - began)} ms under node`);
}
ok(
  "an altered ask does not match it",
  !(await phone.askMatches(d.pub, d.ask.replace("Address", "Password"), d.mac, t.code)),
  "",
);

const answer = { url: "https://addon.example/abc/manifest.json" };
const sealed = await phone.sealAnswer(id, t.code, t.pub, answer);
[s, d] = await call(`/tv/handover/${id}/answer`, sealed);
ok("the phone sends its sealed answer", s === 200, d);
[s, d] = await call(`/tv/handover/${id}`);
ok("the TV finds it on its next poll", s === 200 && d.answer?.ct === sealed.ct, d);
ok(
  "the TV opens it",
  JSON.stringify(await tvOpens(t, id, d.answer)) === JSON.stringify(answer),
  d.answer,
);
ok("what the service keeps is not the answer", !JSON.stringify(d).includes("addon.example"), d);
{
  const wrong = await phone.sealAnswer(id, randomCode(8), t.pub, { url: "elsewhere" });
  ok(
    "an answer sealed with another code does not open",
    (await tvOpens(t, id, wrong)) === null,
    "",
  );
}

[s, d] = await call(`/tv/handover/${id}`, null, {}, "DELETE");
ok("only the TV ends it: no key", s === 401, d);
[s, d] = await call(`/tv/handover/${id}`, null, { Authorization: "Bearer not-the-key" }, "DELETE");
ok("only the TV ends it: another key", s === 404, d);
[s, d] = await call(`/tv/handover/${id}`, null, { Authorization: `Bearer ${key}` }, "DELETE");
ok("the TV ends it", s === 200, d);
[s, d] = await call(`/tv/handover/${id}`);
ok("an ended session is gone", s === 404, d);
[s, d] = await call(`/tv/handover/${id}/answer`, sealed);
ok("a late answer finds nothing", s === 404, d);
[s, d] = await call("/tv/handover/not-an-id");
ok("an id that isn't one is not found", s === 404, d);

// ------------------------------------------------------------------ expiry
if (DB_DIR) {
  const old = await tv(textAsk);
  [, d] = await call("/tv/handover", old.body);
  sql(`UPDATE handovers SET expires = 1 WHERE id = '${d.id}';`);
  const [st] = await call(`/tv/handover/${d.id}`);
  ok("a session ends after ten minutes", st === 404, st);
  const [sa] = await call(`/tv/handover/${d.id}/answer`, sealed);
  ok("an answer after ten minutes finds nothing", sa === 404, sa);
} else console.log("SKIP expiry (set LOCAL_DB_DIR)");

// ------------------------------------------------------------------ sign-ins
{
  const [st, html] = await page(`/tv/oauth/mal/start?h=${id}`);
  ok(
    "a sign-in can't start from an ended session",
    st === 200 && html.includes('"error":"ended"'),
    st,
  );
}
{
  const text = await tv(textAsk);
  [, d] = await call("/tv/handover", text.body);
  const [st, html] = await page(`/tv/oauth/mal/start?h=${d.id}`);
  ok("nor from one that asks for text", st === 200 && html.includes('"error":"ended"'), st);
}
const mal = await tv({
  kind: "signin",
  title: "MyAnimeList",
  hint: "Sign in on your phone.",
  service: "mal",
});
[s, d] = await call("/tv/handover", mal.body);
ok("a TV asks for a MyAnimeList sign-in", s === 201, d);
const malId = d.id;
{
  const [st, html, headers] = await page(`/tv/oauth/mal/start?h=${malId}`);
  if (st === 302) {
    const to = new URL(headers.get("location"));
    ok(
      "the phone goes to MyAnimeList with PKCE and this service's callback",
      to.origin === "https://myanimelist.net" &&
        to.searchParams.get("code_challenge_method") === "plain" &&
        to.searchParams.get("code_challenge")?.length >= 43 &&
        to.searchParams.get("redirect_uri") === `${B}/tv/oauth/mal/callback` &&
        to.searchParams.get("client_id") === "test-client",
      to.toString(),
    );
    const state = to.searchParams.get("state");
    let [cs, back] = await page(`/tv/oauth/mal/callback?state=nope&code=x`);
    ok(
      "a callback for no sign-in is turned away",
      cs === 200 && back.includes('"error":"ended"'),
      cs,
    );
    [cs, back] = await page(`/tv/oauth/mal/callback?state=${state}&error=access_denied`);
    ok(
      "a refused sign-in comes back to its session",
      cs === 200 && back.includes(`"id":"${malId}"`) && back.includes('"error":"denied"'),
      back.slice(0, 200),
    );
    [cs, back] = await page(`/tv/oauth/mal/callback?state=${state}&code=x`);
    ok("a sign-in's state is used once", cs === 200 && back.includes('"error":"ended"'), cs);
  } else {
    ok(
      "without MAL_CLIENT_ID the page says so",
      st === 200 && html.includes('"error":"unavailable"'),
      st,
    );
    console.log(
      "SKIP MyAnimeList redirect (start wrangler dev with --var MAL_CLIENT_ID:test-client)",
    );
  }
}
{
  const ani = await tv({
    kind: "signin",
    title: "AniList",
    hint: "Sign in on your phone.",
    service: "anilist",
  });
  [, d] = await call("/tv/handover", ani.body);
  const [st, , headers] = await page(`/tv/oauth/anilist/start?h=${d.id}`);
  const to = st === 302 ? new URL(headers.get("location")) : null;
  ok(
    "the phone goes to AniList for a token it keeps",
    to?.origin === "https://anilist.co" &&
      to.searchParams.get("response_type") === "token" &&
      !!to.searchParams.get("client_id"),
    st,
  );
  const [cs, html] = await page("/tv/oauth/anilist/callback");
  ok("AniList comes back to the phone page", cs === 200 && html.includes("anilistBack"), cs);
}

// ------------------------------------------------------------------ signing the TV in to Loaf
{
  const noName = await tv({ kind: "setup", title: "Set up your TV", hint: "x" });
  [s, d] = await call("/tv/handover", noName.body);
  ok("a TV that asks to be set up says which it is", s === 422, d);
  const set = await tv({
    kind: "setup",
    title: "Set up your TV",
    hint: "x",
    device: "Living room",
  });
  [s, d] = await call("/tv/handover", set.body);
  ok("a TV asks to be set up", s === 201, d);
  const session = { kind: "session", token: "t", refresh: "r", id: "i", username: "u", vault: "" };
  const out = await phone.sealAnswer(d.id, set.code, set.pub, session);
  [s] = await call(`/tv/handover/${d.id}/answer`, out);
  const [, got] = await call(`/tv/handover/${d.id}`);
  ok(
    "and opens the session it is given",
    s === 200 && JSON.stringify(await tvOpens(set, d.id, got.answer)) === JSON.stringify(session),
    got,
  );
  const [, html] = await page("/tv");
  ok(
    "the page offers the app, and the password for a phone without it",
    html.includes('"harbor://tv/" + id + "." + code') && html.includes('kind: "password"'),
    "",
  );
}

// The apps check themselves against this file (android-tv and macos TvSetup tests).
{
  const v = JSON.parse(readFileSync(new URL("./tv-setup-vector.json", import.meta.url), "utf8"));
  ok("the vector's ask matches its code", await phone.askMatches(v.tvPub, v.ask, v.mac, v.code), v);
  const jwk = { kty: "EC", crv: "P-256", ...v.tvKey };
  const privateKey = await crypto.subtle.importKey(
    "jwk",
    jwk,
    { name: "ECDH", namedCurve: "P-256" },
    false,
    ["deriveBits"],
  );
  const opened = await tvOpens(
    { pub: v.tvPub, code: v.code, pair: { privateKey } },
    v.id,
    v.sealed,
  );
  ok("the vector's answer opens", JSON.stringify(opened) === v.answer, opened);
}

// Last, because it uses up this address's allowance.
let limited = null;
for (let i = 0; i < 61 && !limited; i += 1) {
  const more = await tv(textAsk);
  [s, d] = await call("/tv/handover", more.body);
  if (s === 429) limited = d;
}
ok(
  "opening sessions is limited to 60 an hour",
  limited?.error === "rate_limited" && opened === 60,
  { limited, opened },
);
console.log(failed ? `${failed} FAILED` : "all passed");
process.exit(failed ? 1 : 0);
