/**
 * The page a phone opens from a TV's code (src/handover.ts). It reads the session and the TV's
 * code from the address's fragment, which a browser never sends, so this service never learns the
 * code; it checks the ask was signed with that code, then seals the answer to the TV's key and the
 * code with WebCrypto. The TV opens it in android-tv/.../PhoneHandover.kt with the same labels.
 * No imports, so the TV's unit test can run PHONE_CRYPTO under node.
 */

/** The sealing, shared with the TV's test. Plain script: no backticks, no template holes. */
export const PHONE_CRYPTO = String.raw`
const enc = new TextEncoder();
function b64(bytes) {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s);
}
function unb64(text) {
  const s = atob(text);
  const out = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i += 1) out[i] = s.charCodeAt(i);
  return out;
}
async function hkdf(secret, salt, info) {
  const base = await crypto.subtle.importKey("raw", secret, "HKDF", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits({ name: "HKDF", hash: "SHA-256", salt, info: enc.encode(info) }, base, 256);
  return new Uint8Array(bits);
}
// The mac is read by whoever holds the session's id, so its code is stretched first, salted with
// the TV's key for this session, as the TV does (PhoneHandover.kt ROUNDS).
async function stretch(code, pub) {
  const base = await crypto.subtle.importKey("raw", enc.encode(code), "PBKDF2", false, ["deriveBits"]);
  const bits = await crypto.subtle.deriveBits({ name: "PBKDF2", hash: "SHA-256", salt: enc.encode(pub), iterations: 100000 }, base, 256);
  return new Uint8Array(bits);
}
async function askMatches(pub, ask, mac, code) {
  try {
    const raw = await hkdf(await stretch(code, pub), enc.encode(pub), "harbor-handover-mac");
    const key = await crypto.subtle.importKey("raw", raw, { name: "HMAC", hash: "SHA-256" }, false, ["verify"]);
    return await crypto.subtle.verify("HMAC", key, unb64(mac), enc.encode("ask|" + pub + "|" + ask));
  } catch (e) {
    return false;
  }
}
async function sealAnswer(id, code, tvPub, answer) {
  const pair = await crypto.subtle.generateKey({ name: "ECDH", namedCurve: "P-256" }, false, ["deriveBits"]);
  const pub = b64(new Uint8Array(await crypto.subtle.exportKey("raw", pair.publicKey)));
  const peer = await crypto.subtle.importKey("raw", unb64(tvPub), { name: "ECDH", namedCurve: "P-256" }, false, []);
  const shared = new Uint8Array(await crypto.subtle.deriveBits({ name: "ECDH", public: peer }, pair.privateKey, 256));
  const salt = new Uint8Array([...enc.encode(id), ...enc.encode(code)]);
  const key = await crypto.subtle.importKey("raw", await hkdf(shared, salt, "harbor-handover-key"), "AES-GCM", false, ["encrypt"]);
  const iv = crypto.getRandomValues(new Uint8Array(12));
  const aad = enc.encode("harbor-handover|" + id + "|" + tvPub + "|" + pub);
  const ct = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: aad }, key, enc.encode(JSON.stringify(answer)));
  return { pub, iv: b64(iv), ct: b64(new Uint8Array(ct)) };
}
`;

const PAGE_SCRIPT = String.raw`
const ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const NAMES = { mal: "MyAnimeList", anilist: "AniList" };
const SAVED = "harbor.tv";
const main = document.getElementById("main");
let id = "";
let code = "";

// Not AbortSignal.timeout: phones from before 2022 don't have it. It covers the body too.
function giveUp() {
  const stop = new AbortController();
  setTimeout(() => stop.abort(), 15000);
  return stop.signal;
}
function el(tag, props, ...kids) {
  const n = document.createElement(tag);
  Object.assign(n, props || {});
  for (const k of kids) if (k != null) n.append(k);
  return n;
}
function show(...nodes) {
  main.classList.remove("in");
  void main.offsetWidth;
  main.replaceChildren(...nodes.filter((n) => n != null));
  main.classList.add("in");
}
function sealedNote(service) {
  const text = service === "mal"
    ? "MyAnimeList sends its sign-in through Harbor's service, which passes it to this TV and keeps nothing."
    : "Sealed on this phone with the code from your TV, so only your TV can open it. Harbor's service passes it on without reading it.";
  return el("p", { className: "sealed", textContent: text });
}
/** The help line, with the first web address in it as a link to open apart from this page. */
function helpLine(text) {
  const p = el("p", { className: "help" });
  const m = /https?:\/\/\S+/.exec(text);
  let href = "";
  try { if (m) href = new URL(m[0]).href; } catch (e) {}
  if (!href) {
    p.textContent = text;
    return p;
  }
  p.append(text.slice(0, m.index), el("a", { href, textContent: m[0], rel: "noopener", target: "_blank" }), text.slice(m.index + m[0].length));
  return p;
}
function message(title, text, action) {
  show(el("h1", { textContent: title }), el("p", { className: "hint", textContent: text }), action || null);
}
function busy(text) {
  show(el("p", { className: "hint busy", textContent: text }));
}
function button(label, onClick) {
  const b = el("button", { type: "button", textContent: label });
  b.addEventListener("click", onClick);
  return b;
}
function remember(i, c) {
  try { sessionStorage.setItem(SAVED, JSON.stringify({ id: i, code: c })); } catch (e) {}
}
function recall() {
  try { return JSON.parse(sessionStorage.getItem(SAVED) || "null"); } catch (e) { return null; }
}
function forget() {
  try { sessionStorage.removeItem(SAVED); } catch (e) {}
}
function ended() {
  forget();
  message("This request has ended", "Your TV shows a new code after a while. Scan the one on the screen now.");
}
function offline(retry) {
  message("Harbor's service can't be reached", "Check your phone's connection, then try again.", button("Try again", retry));
}
function normalize(input) {
  const s = String(input || "").toUpperCase().replace(/[\s-]/g, "");
  if (s.length !== 8) return "";
  for (const ch of s) if (!ALPHABET.includes(ch)) return "";
  return s;
}

function askCode(next, note) {
  const input = el("input", { id: "code", autocomplete: "off", autocapitalize: "characters", spellcheck: false, placeholder: "K7QX-4MD2", inputMode: "text" });
  const form = el(
    "form",
    {},
    el("label", { htmlFor: "code", textContent: "Code" }),
    input,
    el("button", { type: "submit", textContent: "Continue" }),
  );
  form.addEventListener("submit", (e) => {
    e.preventDefault();
    const c = normalize(input.value);
    if (!c) {
      input.setCustomValidity("Type the eight letters and numbers on your TV.");
      input.reportValidity();
      return;
    }
    code = c;
    remember(id, code);
    next();
  });
  input.addEventListener("input", () => input.setCustomValidity(""));
  show(el("h1", { textContent: "Type the code on your TV" }), el("p", { className: "hint", textContent: note || "It's the eight letters and numbers under the address." }), form);
  input.focus();
}

/** The session, once its ask is known to come from the TV showing this code. */
async function session(retry) {
  let s;
  try {
    const r = await fetch("/tv/handover/" + encodeURIComponent(id), { cache: "no-store", signal: giveUp() });
    if (r.status === 404) return ended();
    if (!r.ok) throw new Error(String(r.status));
    s = await r.json();
  } catch (e) {
    return offline(retry);
  }
  if (!(await askMatches(s.pub, s.ask, s.mac, code))) {
    code = "";
    remember(id, "");
    return askCode(retry, "That code doesn't match the one on your TV. Check it and type it again.");
  }
  s.request = JSON.parse(s.ask);
  return s;
}

async function send(s, answer, after) {
  busy("Sealing it for your TV…");
  try {
    const sealed = await sealAnswer(id, code, s.pub, answer);
    const r = await fetch("/tv/handover/" + encodeURIComponent(id) + "/answer", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(sealed),
      signal: giveUp(),
    });
    if (r.status === 404) return ended();
    if (!r.ok) throw new Error(String(r.status));
  } catch (e) {
    return offline(() => send(s, answer, after));
  }
  forget();
  message("Sent to your TV", "Your TV has it now. " + (after ? after + " " : "") + "You can close this page.");
}

function textForm(s) {
  const ask = s.request;
  const inputs = [];
  const form = el("form", {});
  for (const f of ask.fields || []) {
    const input = el("input", {
      id: "f-" + f.key,
      type: f.secret ? "password" : "text",
      autocomplete: "off",
      autocapitalize: "off",
      spellcheck: false,
      required: true,
    });
    inputs.push([f.key, input]);
    form.append(el("label", { htmlFor: input.id, textContent: f.label }), input);
  }
  form.append(el("button", { type: "submit", textContent: "Send to your TV" }));
  form.addEventListener("submit", (e) => {
    e.preventDefault();
    const answer = {};
    for (const [key, input] of inputs) answer[key] = input.value.trim();
    send(s, answer);
  });
  show(
    el("h1", { textContent: ask.title }),
    el("p", { className: "hint", textContent: ask.hint }),
    form,
    ask.help ? helpLine(ask.help) : null,
    sealedNote(),
  );
  if (inputs[0]) inputs[0][1].focus();
}

function signIn(s) {
  const ask = s.request;
  const name = NAMES[ask.service] || ask.service;
  show(
    el("h1", { textContent: ask.title }),
    el("p", { className: "hint", textContent: ask.hint }),
    button("Sign in with " + name, () => {
      busy("Opening " + name + "…");
      location.href = "/tv/oauth/" + encodeURIComponent(ask.service) + "/start?h=" + encodeURIComponent(id);
    }),
    sealedNote(ask.service),
  );
}

/** Signing the TV in to Harbor: in the app, or with the password typed here. */
function setup(s) {
  const user = el("input", { id: "f-user", type: "text", autocomplete: "username", autocapitalize: "off", spellcheck: false, required: true });
  const word = el("input", { id: "f-word", type: "password", autocomplete: "current-password", required: true });
  const form = el(
    "form",
    {},
    el("label", { htmlFor: "f-user", textContent: "Username" }),
    user,
    el("label", { htmlFor: "f-word", textContent: "Password" }),
    word,
    el("button", { type: "submit", textContent: "Sign in on the TV" }),
  );
  form.addEventListener("submit", (e) => {
    e.preventDefault();
    // A password keeps its spaces: the apps take it as typed.
    send(s, { kind: "password", username: user.value.trim(), password: word.value }, "If the password isn't right, your TV says so.");
  });
  show(
    el("h1", { textContent: "Set up your TV" }),
    el("p", { className: "hint", textContent: "Only go on if “" + s.request.device + "” is your TV and it shows this code." }),
    el("p", { className: "code", textContent: code.slice(0, 4) + "-" + code.slice(4) }),
    el("a", { className: "open", href: "harbor://tv/" + id + "." + code, textContent: "Open in Harbor" }),
    el("p", { className: "or", textContent: "No Harbor on this phone? Sign in here." }),
    form,
    sealedNote(),
  );
}

async function load() {
  busy("Getting what your TV asks for…");
  const s = await session(load);
  if (!s) return;
  if (s.request.kind === "setup") setup(s);
  else if (s.request.kind === "signin") signIn(s);
  else textForm(s);
}

/** Back from a sign-in: the tokens, sealed like typed text. */
async function finish(answer) {
  const go = async () => {
    busy("Signed in as " + answer.username + ". Sending it to your TV…");
    const s = await session(go);
    if (s) send(s, answer);
  };
  if (!code) return askCode(go);
  go();
}

function tokenEnds(token, seconds) {
  try {
    const claim = JSON.parse(atob(token.split(".")[1].replace(/-/g, "+").replace(/_/g, "/")));
    if (typeof claim.exp === "number") return claim.exp * 1000;
  } catch (e) {}
  return Date.now() + (seconds > 0 ? seconds : 31536000) * 1000;
}

async function anilistBack() {
  const params = new URLSearchParams(location.hash.slice(1));
  history.replaceState(null, "", "/tv");
  const token = params.get("access_token");
  if (!token) return message("AniList didn't sign you in", "Go back to your TV and try again.");
  busy("Signed in. Getting your AniList name…");
  let viewer;
  try {
    const r = await fetch("https://graphql.anilist.co", {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "application/json", Authorization: "Bearer " + token },
      body: JSON.stringify({ query: "query { Viewer { id name } }" }),
      signal: giveUp(),
    });
    viewer = (await r.json()).data.Viewer;
  } catch (e) {
    return message("AniList didn't answer", "Go back to your TV and try again.");
  }
  finish({
    access_token: token,
    refresh_token: "",
    expires_at: String(tokenEnds(token, Number(params.get("expires_in")))),
    username: String(viewer.name),
    user_id: String(viewer.id),
  });
}

function start() {
  const saved = recall();
  id = (saved && saved.id) || "";
  code = (saved && saved.code) || "";
  const path = location.pathname.replace(/\/+$/, "");
  if (path.endsWith("/oauth/anilist/callback")) {
    if (!id) return ended();
    return anilistBack();
  }
  const result = document.getElementById("result");
  if (result) {
    const r = JSON.parse(result.textContent);
    history.replaceState(null, "", "/tv");
    if (r.id !== id) code = "";
    id = r.id || "";
    if (!id || r.error === "ended") return ended();
    if (r.error === "denied") return message("MyAnimeList didn't sign you in", "Go back to your TV and try again.");
    if (r.error === "unavailable") return message("MyAnimeList isn't ready yet", "Harbor's service isn't set up for it. Connect it from Harbor on a Mac for now.");
    if (r.error) return message("MyAnimeList didn't sign you in", "Something went wrong there. Go back to your TV and try again.");
    const { id: _, ...answer } = r;
    return finish(answer);
  }
  const frag = location.hash.slice(1);
  if (frag) {
    const parts = frag.split(".");
    id = parts[0] || "";
    code = normalize(parts[1]);
    remember(id, code);
    history.replaceState(null, "", "/tv");
  }
  if (!id) return message("Open this from your TV", "On your TV, open a page that asks for your phone, then scan the code it shows.");
  if (!code) return askCode(load);
  load();
}
start();
`;

const STYLE = `
:root { color-scheme: dark; }
* { box-sizing: border-box; }
body { margin: 0; min-height: 100vh; background: #0b0c0e; color: #f5f5f7; font: 16px/1.45 -apple-system, BlinkMacSystemFont, "Inter", "Segoe UI", Roboto, sans-serif; display: flex; justify-content: center; padding: 28px 18px; }
.wrap { width: 100%; max-width: 440px; }
.mark { font-weight: 700; letter-spacing: -0.02em; color: #9c9fa6; margin: 4px 4px 18px; }
main { background: #17191d; border-radius: 20px; padding: 24px 22px; }
main.in { animation: arrive 260ms cubic-bezier(0, 0, 0.2, 1); }
@keyframes arrive { from { opacity: 0; transform: translateY(8px); } to { opacity: 1; transform: none; } }
h1 { font-size: 24px; line-height: 1.2; letter-spacing: -0.02em; margin: 0 0 8px; }
.hint { color: #9c9fa6; margin: 0 0 18px; }
.busy, .hint:last-child { margin: 0; }
.help { color: #9c9fa6; font-size: 14px; margin: 14px 0 0; }
.help a { color: #f5f5f7; overflow-wrap: anywhere; }
.sealed { color: #63666d; font-size: 13px; margin: 18px 0 0; }
form { display: flex; flex-direction: column; gap: 8px; }
label { font-weight: 600; font-size: 15px; margin-top: 6px; }
input { width: 100%; font: inherit; color: #f5f5f7; background: #25282d; border: 1px solid transparent; border-radius: 12px; padding: 13px 14px; outline: none; transition: border-color 160ms; }
input:focus { border-color: #9c9fa6; }
#code { font-size: 26px; font-weight: 700; letter-spacing: 0.12em; text-transform: uppercase; text-align: center; }
button { margin-top: 12px; width: 100%; font: inherit; font-weight: 600; color: #0b0c0e; background: #f5f5f7; border: 0; border-radius: 12px; padding: 14px; cursor: pointer; transition: transform 160ms, opacity 160ms; }
.code { font-size: 26px; font-weight: 700; letter-spacing: 0.12em; text-align: center; margin: 0 0 18px; }
.open { display: block; text-align: center; font-weight: 600; color: #0b0c0e; background: #f5f5f7; border-radius: 12px; padding: 14px; text-decoration: none; transition: transform 160ms, opacity 160ms; }
.or { color: #9c9fa6; text-align: center; font-size: 14px; margin: 22px 0 6px; }
.open:active, button:active { transform: scale(0.98); opacity: 0.85; }
@media (prefers-reduced-motion: reduce) { main.in { animation-duration: 1ms; } }
`;

/** The page; `result` is a finished MyAnimeList sign-in (or why it failed), for the page to seal. */
export function page(nonce: string, result?: Record<string, string>): string {
  // Kept out of any script's reach: "<" can't close the data block.
  const data = result
    ? `<script type="application/json" id="result">${JSON.stringify(result).replace(/</g, "\\u003c")}</script>`
    : "";
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="referrer" content="no-referrer">
<title>Harbor: send to your TV</title>
<style nonce="${nonce}">${STYLE}</style>
</head>
<body>
<div class="wrap">
<div class="mark">Harbor</div>
<main id="main" class="in"><p class="hint busy">Loading…</p></main>
</div>
${data}
<script nonce="${nonce}">
(() => {
${PHONE_CRYPTO}
${PAGE_SCRIPT}
})();
</script>
</body>
</html>`;
}
