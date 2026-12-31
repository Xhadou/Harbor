// Writes the icons people can choose instead of the app's own, to src/assets/app-icons:
// node docs/identity/v2/choice-icons.mjs   (needs Google Chrome; CHROME names another one)
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import vm from "node:vm";

const here = fileURLToPath(new URL("./", import.meta.url));
const root = path.join(here, "../../..");
const CHROME = process.env.CHROME ?? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";
const box = { window: {} };
vm.createContext(box);
for (const file of ["marks.js", "lit.js"])
  vm.runInContext(fs.readFileSync(path.join(here, file), "utf8"), box);
const { DOME, score, shut, nose, fill } = box.window.LoafMarks;
const { coat, tone, SILVER } = box.window.LoafLit;

const CAP = "M0 0H100V51Q84 38 50 37.500Q16 38 0 51Z";
const dark = ["#1D1D21", "#0B0B0D"];
const lit = (h) => {
  const c = tone(coat({ h, k: 1 }));
  return { ground: dark, body: c.body, bake: c.bake, cut: c.crumb, ink: c.ink };
};
// Drawn by hand: made smaller by a computer, it was mud.
const PIXELS = [
  "..B..........B..",
  "..BB........BB..",
  "..BBBBBBBBBBBB..",
  "..BBBBCBCBCBBB..",
  "..BBBBCBCBCBBB..",
  ".BBBBCBCBCBBBBB.",
  ".BBBBBBBBBBBBBB.",
  ".WWWWWWWWWWWWWW.",
  ".WKWWKWWWWKWWKW.",
  ".WWKKWWWWWWKKWW.",
  ".WWWWWWKKWWWWWW.",
  ".WWWWWWWWWWWWWW.",
  "..WWWWWWWWWWWW..",
];
const dotted = (rows) => {
  const colours = { B: "#A9A6D6", W: "#F5F5F7", C: "#2A2350", K: "#17122F" };
  const one = 72 / 16;
  return rows
    .flatMap((row, y) =>
      [...row].map((c, x) =>
        c === "."
          ? ""
          : `<rect x="${14 + x * one}" y="${50 - (rows.length * one) / 2 + y * one}" width="${one + 0.05}" height="${one + 0.05}" shape-rendering="crispEdges" fill="${colours[c]}"/>`,
      ),
    )
    .join("");
};
/** The cat of the app's icon in other colours; `line` draws it as an outline. */
const draw = ({ ground: [from, to], body, bake, cut, ink, line, over = "", dots }) => {
  const outline = (d) =>
    `<path d="${d}" fill="none" stroke="${line}" stroke-width="1.6" stroke-linejoin="round"/>`;
  const cuts = [-13, 0, 13].map((x) => score(47 + x, 46, 53 + x, 27, 5));
  const inside = () =>
    line
      ? outline(DOME) + `<g clip-path="url(#head)">${outline(CAP)}</g>` + cuts.map(outline).join("")
      : fill(DOME, body) +
        `<g clip-path="url(#head)">${fill(CAP, bake)}</g>` +
        cuts.map((d) => fill(d, cut)).join("");
  const face = () =>
    shut(27.5, 62, 7, line ? 2 : 4.6, ink) +
    shut(72.5, 62, 7, line ? 2 : 4.6, ink) +
    nose(50, 65.5, 1, ink);
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="1024" height="1024"><defs><linearGradient id="g" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="${from}"/><stop offset="1" stop-color="${to}"/></linearGradient><clipPath id="head"><path d="${DOME}"/></clipPath></defs><rect width="100" height="100" fill="url(#g)"/>${over}${dots ? dotted(dots) : `<g transform="translate(50 50) scale(0.7) translate(-50 -49)">${inside()}${face()}</g>`}</svg>`;
};
const grid = [10, 20, 30, 40, 50, 60, 70, 80, 90]
  .map(
    (n) =>
      `<path d="M${n} 0V100M0 ${n}H100" stroke="#fff" stroke-opacity=".12" stroke-width=".4"/>`,
  )
  .join("");
const night = { body: "#26262B", bake: "#131316", cut: "#F5F5F7", ink: "#F5F5F7" };

const silver = tone(SILVER);
const ICONS = {
  silver: {
    ground: dark,
    body: silver.body,
    bake: silver.bake,
    cut: silver.crumb,
    ink: silver.ink,
  },
  ember: lit(25),
  honey: lit(88),
  moss: lit(145),
  tide: lit(205),
  dusk: lit(262),
  plum: lit(308),
  rose: lit(355),
  "black-cat": { ground: ["#FFFFFF", "#E4E4E8"], ...night },
  cream: {
    ground: ["#F6EFE2", "#E6D9C2"],
    body: "#FFFDF8",
    bake: "#D9B98A",
    cut: "#8A5A2B",
    ink: "#4A3018",
  },
  blueprint: { ground: ["#1B4F9C", "#123A78"], line: "#FFFFFF", ink: "#FFFFFF", over: grid },
  pixel: { ground: ["#2A2350", "#17122F"], dots: PIXELS },
};
const SIZE = 256;

const jobs = Object.entries(ICONS).map(([name, look]) => ({
  name,
  src: `data:image/svg+xml;base64,${Buffer.from(draw(look)).toString("base64")}`,
}));
const page = `<!doctype html><pre id="out"></pre><script>
(async () => {
  const out = {};
  for (const { name, src } of ${JSON.stringify(jobs)}) {
    const img = new Image();
    img.src = src;
    await img.decode();
    const canvas = document.createElement("canvas");
    canvas.width = canvas.height = ${SIZE};
    const c = canvas.getContext("2d");
    // As large in its square as the system draws an app's own icon.
    const edge = ${SIZE} * 0.098, side = ${SIZE} - 2 * edge;
    c.beginPath();
    c.roundRect(edge, edge, side, side, side * 0.224);
    c.clip();
    c.drawImage(img, edge, edge, side, side);
    out[name] = canvas.toDataURL("image/png").split(",")[1];
  }
  document.getElementById("out").textContent = JSON.stringify(out);
})();
</script>`;
const work = fs.mkdtempSync(path.join(os.tmpdir(), "loaf-icons-"));
fs.writeFileSync(path.join(work, "page.html"), page);
const dom = execFileSync(
  CHROME,
  [
    "--headless=new",
    `--user-data-dir=${path.join(work, "profile")}`,
    "--virtual-time-budget=20000",
    "--dump-dom",
    `file://${path.join(work, "page.html")}`,
  ],
  { maxBuffer: 1 << 28, stdio: ["ignore", "pipe", "ignore"], timeout: 60_000 },
).toString();
fs.rmSync(work, { recursive: true, force: true });
const drawn = JSON.parse(/<pre id="out">(\{.*?\})<\/pre>/s.exec(dom)[1]);
const out = process.env.OUT ?? path.join(root, "src/assets/app-icons");
fs.mkdirSync(out, { recursive: true });
for (const [name, data] of Object.entries(drawn))
  fs.writeFileSync(path.join(out, `${name}.png`), Buffer.from(data, "base64"));
console.log(Object.keys(drawn).join(", "));
