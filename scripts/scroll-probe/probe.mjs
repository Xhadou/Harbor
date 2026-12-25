import { spawn } from "node:child_process";
import { mkdtempSync, writeFileSync } from "node:fs";
import { join, resolve } from "node:path";
const [exe, page, ...extra] = process.argv.slice(2);
const dir = mkdtempSync(join(process.env.RUNNER_TEMP ?? import.meta.dirname, "profile-"));
const port = 9377;
const child = spawn(
  exe,
  [
    `--remote-debugging-port=${port}`,
    `--user-data-dir=${dir}`,
    "--no-first-run",
    "--window-size=976,680",
    ...extra,
    "about:blank",
  ],
  { stdio: "ignore" },
);
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
let target;
for (let i = 0; i < 60 && !target; i++) {
  await wait(500);
  try {
    target = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find(
      (t) => t.type === "page",
    );
  } catch {}
}
const ws = new WebSocket(target.webSocketDebuggerUrl);
await new Promise((r) => (ws.onopen = r));
let id = 0;
const open = new Map();
let layers;
const seen = {};
ws.onmessage = ({ data }) => {
  const m = JSON.parse(data);
  if (m.id) {
    open.get(m.id)(m.result ?? m.error);
    open.delete(m.id);
  } else if (m.method?.startsWith("LayerTree")) {
    seen[m.method] = (seen[m.method] ?? 0) + 1;
    if (m.params.layers) layers = m.params.layers;
  }
};
const cdp = (method, params = {}) =>
  new Promise((r) => {
    open.set(++id, r);
    ws.send(JSON.stringify({ id, method, params }));
  });
const js = async (expression) =>
  (await cdp("Runtime.evaluate", { expression, returnByValue: true })).result?.value;
const mouse = (type, x, y, more = {}) => cdp("Input.dispatchMouseEvent", { type, x, y, ...more });
await cdp("Page.enable");
await cdp("DOM.enable");
console.log("LayerTree", JSON.stringify(await cdp("LayerTree.enable")));
await cdp("Emulation.setDeviceMetricsOverride", {
  width: 960,
  height: 600,
  deviceScaleFactor: 1,
  mobile: false,
});
const hide = (s) =>
  `document.querySelectorAll(${JSON.stringify(s)}).forEach((e) => (e.style.display = "none"))`;
const tries = {
  "as it is": "",
  "no edges": hide(".window-edge"),
  "no buttons": hide(".window-buttons"),
  "no shell": hide(".windows-shell"),
  ...(await import("./tries.mjs")).default,
};
console.log(await js("navigator.userAgent"), process.argv.slice(4).join(" "));
for (const [name, change] of Object.entries(tries)) {
  await cdp("Page.navigate", {
    url:
      "file://" +
      resolve(page)
        .replaceAll("\\", "/")
        .replace(/^(\w:)/, "/$1"),
  });
  await wait(1200);
  if (change) await js(change);
  await wait(400);
  await mouse("mouseMoved", 400, 300);
  for (let i = 0; i < 3; i++) {
    await mouse("mouseWheel", 400, 300, { deltaX: 0, deltaY: 100 });
    await wait(250);
  }
  const top = `document.querySelector(".gate").scrollTop`;
  const from = await js(top);
  await mouse("mouseMoved", 952, 360);
  await wait(60);
  await mouse("mouseMoved", 954, 367);
  await wait(400);
  const shot = await cdp("Page.captureScreenshot", {
    clip: { x: 900, y: 0, width: 60, height: 600, scale: 1 },
  });
  if (process.env.SHOTS)
    writeFileSync(
      join(process.env.SHOTS, `${name.replace(/\W+/g, "-")}.png`),
      Buffer.from(shot.data, "base64"),
    );
  await mouse("mousePressed", 954, 367, { button: "left", buttons: 1, clickCount: 1 });
  await wait(200);
  for (let i = 1; i <= 10; i++) {
    await mouse("mouseMoved", 954, 367 - i * 6, { button: "left", buttons: 1 });
    await wait(40);
  }
  await mouse("mouseReleased", 954, 307, { button: "left", clickCount: 1 });
  await wait(500);
  layers = undefined;
  await cdp("LayerTree.disable");
  await cdp("LayerTree.enable");
  await js(
    "document.body.style.outline = `1px solid rgba(0,0,0,0.0${Math.ceil(Math.random()*9)})`",
  );
  await wait(500);
  console.log(
    `\n${name}: drag ${from} to ${await js(top)}, bar takes ${await js(`(() => { const e = document.querySelector(".gate"); return e.offsetWidth - e.clientWidth; })()`)} px of the page`,
  );
  for (const l of layers ?? []) {
    const why = await cdp("LayerTree.compositingReasons", { layerId: l.layerId });
    console.log(
      "  ",
      l.width + "x" + l.height,
      "at",
      l.offsetX + "," + l.offsetY + " " + (l.transform ? l.transform.slice(12, 14).join(",") : ""),
      l.drawsContent ? "draws" : "empty",
      (why.compositingReasonIds ?? []).join(","),
      JSON.stringify(l.scrollRects ?? ""),
    );
  }
}
ws.close();
child.kill();
await wait(2000);

console.log(JSON.stringify(seen));
