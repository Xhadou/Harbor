// Writes the cat's movements for the Swift and the Android apps, and poses to check them against:
// node docs/identity/v2/export-swift.mjs
import fs from "node:fs";
import vm from "node:vm";

const here = new URL("./", import.meta.url);
const kit = new URL("../../../macos/Harbor/", here);
const box = { window: {} };
vm.createContext(box);
for (const file of ["marks.js", "rig.js", "scenes.js"])
  vm.runInContext(fs.readFileSync(new URL(file, here), "utf8"), box);
const { scenes, poseAt } = box.window.LoafScenes;

const NAMES = ["loafing", "ride"];
const keys = Object.fromEntries(
  NAMES.map((name) => {
    const { T, wave, breaths, once = false, phase = 0, k } = scenes[name];
    return [name, { length: T, wave, breaths, once, phase, keys: k }];
  }),
);
const lines = JSON.stringify(keys).replaceAll(/(?<=\]\],)(?=")/g, "\n");
fs.writeFileSync(
  new URL("Sources/HarborKit/Loaf/LoafKeys.swift", kit),
  `// Made by docs/identity/v2/export-swift.mjs from scenes.js, where the movements are drawn. Don't edit.\n\nextension LoafScene {\n    static let written = #"""\n${lines
    .split("\n")
    .map((l) => `    ${l}`)
    .join("\n")}\n    """#\n}\n`,
);
fs.writeFileSync(
  new URL("../../../src/lib/loaf/keys.ts", here),
  `// Made by docs/identity/v2/export-swift.mjs from scenes.js, where the movements are drawn. Don't edit.\nimport type { LoafSceneName, LoafScript } from "./scene";\n\nexport const LOAF_KEYS: Record<LoafSceneName, LoafScript> = ${lines};\n`,
);
fs.writeFileSync(
  new URL("../../../android-tv/loaf/src/main/java/app/loaf/cat/Keys.kt", here),
  `package app.loaf.cat\n\n// Made by docs/identity/v2/export-swift.mjs from scenes.js, where the movements are drawn. Don't edit.\n\ninternal const val WRITTEN = """\n${lines}\n"""\n`,
);
const poses = NAMES.flatMap((scene) =>
  [0, 0.7, 1.9, 2.9, 3.6, 5.1, 6.15, 7.4]
    .filter((t) => t < scenes[scene].T)
    .map((time) => ({ scene, time, pose: poseAt(scene, time + 1e-6) })),
);
fs.writeFileSync(
  new URL("Tests/HarborKitTests/Fixtures/loaf-poses.json", kit),
  `${JSON.stringify(poses, (_, v) => (typeof v === "number" ? Number(v.toFixed(5)) : v))}\n`,
);
