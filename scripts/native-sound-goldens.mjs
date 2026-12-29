// What the released app's sounds (src/lib/sfx.ts) come to in a browser's own oscillators, for the
// Swift port (HarborKit/Sounds) to be held against: loudness and turns of each 5 ms.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-sound-goldens.mjs <a Chromium to run without a window>
//
// With --check: only whether sfx.ts is still the one they were made from. No browser is needed for that.
import { createHash } from "node:crypto";
import { spawn } from "node:child_process";
import { mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const source = readFileSync(path.join(root, "src/lib/sfx.ts"), "utf8");
/** Changes along with the fixture. */
const madeFrom = "aae0e707b047eff4f4012fa84eb506d07103d4fc3df48a62c3a6b1ad781dd3a9";
const now = createHash("sha256").update(source).digest("hex");
if (process.argv[2] === "--check") {
  if (now === madeFrom) process.exit(0);
  console.error("sfx.ts has changed: make the sounds anew");
  process.exit(1);
}
const sfx = ts
  .transpileModule(source, {
    compilerOptions: { target: "ES2022", module: "ESNext" },
  })
  .outputText.replace("export const SFX", "const SFX");

const page = `<!doctype html><script type="module">
const tell = (body) => fetch("/", { method: "POST", body });
window.onunhandledrejection = (e) => tell(String(e.reason?.stack ?? e.reason));
window.onerror = (m) => tell("error: " + m);
const RATE = 48000, later = [];
// A sound's second tone comes from a timer: it is put where the timer would have it.
window.setTimeout = (f, ms) => { later.push([f, ms]); return 0; };
${sfx}
const calls = {
  hover: () => SFX.hover(), click: () => SFX.click(), open: () => SFX.open(), close: () => SFX.close(),
  step: () => SFX.navigate("down", "light"),
  "card.up": () => SFX.navigate("up", "movie"), "card.down": () => SFX.navigate("down", "movie"),
  "volume.up": () => SFX.volumeChange(true), "volume.down": () => SFX.volumeChange(false),
};
const out = {};
for (const theme of ["glass", "modern", "retro", "cinematic"]) for (const [name, call] of Object.entries(calls)) {
  // Each tone is rendered from nothing and laid where its timer would have it: a browser misreads
  // the pitch of a tone that starts inside one of its blocks, which in the app is left to chance.
  const d = new Float32Array(RATE * 1.5), n = RATE / 200;
  const tone = async (f, at) => {
    const real = new OfflineAudioContext(1, d.length, RATE);
    const ctx = new Proxy(real, { get: (t, k) => k === "state" ? "running" : typeof t[k] === "function" ? t[k].bind(t) : t[k] });
    window.AudioContext = function () { return ctx; };
    SFX.ctx = null; SFX.masterGain = null;
    SFX.setTheme(theme); SFX.setVolume(1);
    f();
    const heard = (await real.startRendering()).getChannelData(0);
    for (let i = at; i < d.length; i++) d[i] += heard[i - at];
  };
  later.length = 0;
  await tone(call, 0);
  for (const [f, ms] of later.splice(0)) await tone(f, Math.round(ms * RATE / 1000));
  let end = d.length; while (end > 0 && Math.abs(d[end - 1]) < 1e-7) end--;
  const loud = [], turns = [];
  for (let i = 0; i < end; i += n) {
    let sum = 0, z = 0;
    for (let j = i; j < Math.min(i + n, d.length); j++) { sum += d[j] * d[j]; if (j > 0 && (d[j] > 0) !== (d[j - 1] > 0)) z++; }
    loud.push(Number(Math.sqrt(sum / n).toPrecision(4))); turns.push(z);
  }
  out[theme + "." + name] = { loud, turns, first: [...d.slice(0, 120)].map((x) => Number(x.toPrecision(4))) };
}
await tell(JSON.stringify(out));
</script>`;

// The page is served to the browser and posts back what it heard.
const text = await new Promise((done, fail) => {
  const dir = mkdtempSync(path.join(tmpdir(), "harbor-sfx-"));
  const server = createServer(async (req, res) => {
    if (req.method !== "POST")
      return void res.setHeader("content-type", "text/html").end(req.url === "/" ? page : "");
    let body = "";
    for await (const part of req) body += part;
    res.end();
    browser.once("exit", () => rmSync(dir, { recursive: true, force: true }));
    browser.kill();
    server.close();
    body.startsWith("{") ? done(body) : fail(new Error(body));
  }).listen(0, "127.0.0.1", () => {
    browser = spawn(
      process.argv[2],
      [`--user-data-dir=${dir}`, `http://127.0.0.1:${server.address().port}/`],
      { stdio: "ignore" },
    );
  });
  let browser;
});
writeFileSync(
  path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/sounds.json"),
  text + "\n",
);
console.log(Object.keys(JSON.parse(text)).length, "sounds");
if (now !== madeFrom) console.log(`Set madeFrom to ${now}`);
