// What the released app says of its buffer sizes, the mpv options its choices come to and the
// curves it draws, for the Swift port (HarborKit/Playback/BufferProfile.swift) to be held against.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-picture-goldens.mjs
import { readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import ts from "typescript";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const src = (p) => import(pathToFileURL(path.join(root, "src/lib/player", p)).href);
const buffer = await src("buffer-profile.ts");
const { compileMpvOptions } = await src("mpv-tuning.ts");

const GB = 1024 ** 3;
const buffers = [];
for (const memory of [0, 2 * GB, 4 * GB, 8 * GB, 16 * GB, 24 * GB, 64 * GB])
  for (const id of buffer.BUFFER_SIZES) {
    const p = buffer.effectiveBufferProfile(id, memory);
    const raw = buffer.bufferProfileFor(id);
    const bytes = buffer.bufferTotalBytes(p);
    buffers.push({
      memory,
      id,
      ahead: p.readaheadSecs,
      wait: p.pauseWaitSecs,
      bytes,
      size: buffer.formatBufferMemory(bytes),
      capped: raw != null && bytes < buffer.bufferTotalBytes(raw),
    });
  }

const options = [
  { mpvQuality: "balanced", mpvHwdec: "auto", mpvBufferSize: "auto" },
  { mpvQuality: "performance", mpvHwdec: "off", mpvBufferSize: "small", mpvDownmixStereo: true },
  {
    mpvQuality: "quality",
    mpvHwdec: "on",
    mpvBufferSize: "large",
    audioDevice: "coreaudio/x",
    playerDisplayPanel: "oled",
    playerHdrToSdr: true,
    mpvTweaks: { gamma: "5", "tone-mapping": "hable" },
  },
].map((settings) => ({
  settings,
  lines: compileMpvOptions(settings, { totalPhysBytes: 16 * GB })
    .split("\n")
    .filter(Boolean),
}));

const dials = readFileSync(path.join(root, "src/views/settings/mpv-panel/dials.tsx"), "utf8");
const part = dials.slice(dials.indexOf("const TONE_PEAK"), dials.indexOf("function ToneCurve("));
const curve = new Function(ts.transpile(part) + "; return toneCurveY;")();
const curves = Object.fromEntries(
  ["", "bt.2390", "hable", "mobius", "reinhard", "spline"].map((k) => [
    k,
    Array.from({ length: 33 }, (_, i) => Math.max(0, Math.min(1, curve(k, i / 32)))),
  ]),
);

writeFileSync(
  path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/picture.json"),
  JSON.stringify({ buffers, options, curves }) + "\n",
);
console.log(
  buffers.length,
  "sizes,",
  options.length,
  "settings,",
  Object.keys(curves).length,
  "curves",
);
