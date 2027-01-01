// Writes the opening's outlines for the iPhone and the Android app, its first picture for both systems' start
// screens, and poses to check the apps against: node docs/identity/v2/phone-launch/export.mjs
import fs from "node:fs";
import "./opening.js";

const { shapes, pose, frame, T } = globalThis.LoafLaunch;
const root = new URL("../../../../", import.meta.url);
const write = (path, text) => {
  const at = new URL(path, root);
  fs.mkdirSync(new URL("./", at), { recursive: true });
  fs.writeFileSync(at, text);
};

// Hundredths, x and y in turn; one outline to a line.
const lines = ["bun", "loaf", "word", "ears"].flatMap((k) =>
  shapes[k].map((s) => s.flatMap((p) => p.map((v) => Math.round(v * 100))).join(" ")),
);
const note = "Made by docs/identity/v2/phone-launch/export.mjs. Don't edit.";
write(
  "ios/Sources/HarborPhone/Look/LoafWordShapes.swift",
  `// ${note}\n\nextension LoafWord {\n    static let written = """\n${lines.map((l) => `    ${l}`).join("\n")}\n    """\n}\n`,
);
write(
  "android-tv/phone/src/main/java/app/harbor/phone/look/LoafWordShapes.kt",
  `package app.harbor.phone.look\n\n// ${note}\n\ninternal const val LOAF_WORD = """\n${lines.join("\n")}\n"""\n`,
);

const round = (v) => Number(v.toFixed(2));
write(
  "docs/identity/v2/phone-launch/poses.json",
  `${JSON.stringify(
    [0, 0.2, 0.34, 0.45, 0.6, 0.75, 0.9, 1.15, 1.25, 1.35, 1.7, T.stands].map((time) => {
      const p = pose(time);
      const some = (all) =>
        all.map((s) =>
          s
            .filter((_, i) => i % 16 === 0)
            .flat()
            .map(round),
        );
      return {
        time,
        letters: some(p.letters),
        ears: some(p.ears),
        cuts: p.cuts.map((c) => c.map(round)),
      };
    }),
  )}\n`,
);

// The bun where the word's box has it: 220 wide and 70 high, in the middle of the screen.
const WIDE = 220;
const HIGH = 70;
const by = WIDE / 336;
const bun = (dx, dy) =>
  `${frame(0).body.split("Z").slice(0, 4).join("Z")}Z`.replaceAll(
    /(-?[\d.]+) (-?[\d.]+)/g,
    (_, x, y) => `${round(x * by + dx)} ${round(y * by + dy)}`,
  );
const foot = HIGH / 2 + 53 * by;
write(
  "ios/App/Harbor/Assets.xcassets/Bun.imageset/bun.svg",
  `<svg xmlns="http://www.w3.org/2000/svg" width="64" height="${HIGH}" viewBox="0 0 64 ${HIGH}"><path fill="#F5F5F7" d="${bun(32 - WIDE / 2, foot)}"/></svg>\n`,
);
write(
  "ios/App/Harbor/Assets.xcassets/Bun.imageset/Contents.json",
  '{"images":[{"filename":"bun.svg","idiom":"universal"}],"info":{"author":"xcode","version":1}}\n',
);
// Android's start screen gives an icon 288 dp.
const SIDE = 288;
write(
  "android-tv/phone/src/main/res/drawable/loaf_bun.xml",
  `<?xml version="1.0" encoding="utf-8"?>\n<!-- ${note} -->\n<vector xmlns:android="http://schemas.android.com/apk/res/android"\n    android:width="${SIDE}dp" android:height="${SIDE}dp"\n    android:viewportWidth="${SIDE}" android:viewportHeight="${SIDE}">\n    <path android:fillColor="#FFF5F5F7" android:pathData="${bun((SIDE - WIDE) / 2, SIDE / 2 - HIGH / 2 + foot)}" />\n</vector>\n`,
);
