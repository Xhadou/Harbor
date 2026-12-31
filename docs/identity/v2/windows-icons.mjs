// Writes the Windows app's icon files from the artwork in icon/:
// node docs/identity/v2/windows-icons.mjs   (needs Google Chrome; CHROME names another one)
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";

const here = fileURLToPath(new URL("./", import.meta.url));
const root = path.join(here, "../../..");
const CHROME = process.env.CHROME ?? "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome";

// Small sizes have a drawing of their own, with fewer and heavier parts.
const art = (size) => (size <= 16 ? "white-16" : size <= 44 ? "white-32" : "white");
const ICO = [32, 16, 20, 24, 40, 48, 64, 256]; // Tauri takes the first one for its window.
const PNG = {
  "32x32.png": 32,
  "64x64.png": 64,
  "128x128.png": 128,
  "128x128@2x.png": 256,
  "icon.png": 512,
  "StoreLogo.png": 50,
  ...Object.fromEntries(
    [30, 44, 71, 89, 107, 142, 150, 284, 310].map((n) => [`Square${n}x${n}Logo.png`, n]),
  ),
};
const FAVICON = 200;

const sizes = [...new Set([...ICO, ...Object.values(PNG), FAVICON])];
const sources = Object.fromEntries(
  ["white", "white-32", "white-16"].map((name) => [
    name,
    `data:image/svg+xml;base64,${fs.readFileSync(path.join(here, "icon", `${name}.svg`)).toString("base64")}`,
  ]),
);
const jobs = sizes.map((size) => ({ size, src: sources[art(size)] }));
const page = `<!doctype html><pre id="out"></pre><script>
(async () => {
  const out = {};
  for (const { size, src } of ${JSON.stringify(jobs)}) {
    const img = new Image();
    img.src = src;
    await img.decode();
    const canvas = document.createElement("canvas");
    canvas.width = canvas.height = size;
    const c = canvas.getContext("2d");
    c.beginPath();
    c.roundRect(0, 0, size, size, size * 0.224);
    c.clip();
    c.drawImage(img, 0, 0, size, size);
    out[size] = canvas.toDataURL("image/png").split(",")[1];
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
const png = (size) => Buffer.from(drawn[size], "base64");

const icons = path.join(root, "src-tauri/icons");
for (const [name, size] of Object.entries(PNG)) fs.writeFileSync(path.join(icons, name), png(size));
fs.writeFileSync(path.join(root, "public/favicon.png"), png(FAVICON));

const head = Buffer.alloc(6 + 16 * ICO.length);
head.writeUInt16LE(1, 2);
head.writeUInt16LE(ICO.length, 4);
let at = head.length;
ICO.forEach((size, i) => {
  const entry = 6 + 16 * i;
  head.writeUInt8(size % 256, entry);
  head.writeUInt8(size % 256, entry + 1);
  head.writeUInt16LE(1, entry + 4);
  head.writeUInt16LE(32, entry + 6);
  head.writeUInt32LE(png(size).length, entry + 8);
  head.writeUInt32LE(at, entry + 12);
  at += png(size).length;
});
fs.writeFileSync(path.join(icons, "icon.ico"), Buffer.concat([head, ...ICO.map(png)]));
console.log(`${Object.keys(PNG).length} pictures, favicon.png and icon.ico (${ICO.join(", ")})`);
