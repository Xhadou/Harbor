// Writes the native Mac app's words, macos/Harbor/Strings/<language>.json, from the locale files
// of the current app. Only keys the Swift code uses are written: tr("…") and trKey("…").
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-strings.mjs [--check] [--golden]
//
// Words the bundled lists bring along come from native-lists.mjs.
//
// Words the current app doesn't have go in macos/Harbor/Strings/own.json as { key: { de: "…", … } }.
// "de!" there stands also where the current app has a word.
// --check writes nothing, and fails when a table is out of date or a translation is missing.
// --golden also writes what the TypeScript answers, for WordsTests.
import { existsSync, readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const load = (file) => import(pathToFileURL(path.join(root, file)).href);
const { LANGUAGES } = await load("src/lib/i18n/languages.ts");
const translate = await load("src/lib/i18n/translate.ts");
const store = await load("src/lib/i18n/store.ts");
const check = process.argv.includes("--check");
const out = path.join(root, "macos/Harbor/Strings");
const codes = LANGUAGES.map((l) => l.code);
const FORMS = ["one", "few", "many"];

const swiftFiles = (dir) =>
  readdirSync(dir).flatMap((name) => {
    const file = path.join(dir, name);
    if (statSync(file).isDirectory()) return swiftFiles(file);
    return file.endsWith(".swift") ? [file] : [];
  });

const used = new Set();
const interpolated = [];
// The iPhone app reads the same tables.
const sources = ["macos/Harbor/Sources", "ios/Sources/HarborPhone"].map((d) => path.join(root, d));
for (const file of sources.filter((d) => existsSync(d)).flatMap(swiftFiles)) {
  const code = readFileSync(file, "utf8").replace(/^\s*\/\/.*$/gm, "");
  for (const m of code.matchAll(/\btr(?:Key)?\(\s*"((?:[^"\\]|\\.)*)"/g)) {
    if (m[1].includes("\\(")) interpolated.push(`${path.relative(root, file)}: ${m[1]}`);
    else
      used.add(
        m[1]
          .replace(/\\u\{([0-9a-fA-F]+)\}/g, (_, h) => String.fromCodePoint(parseInt(h, 16)))
          .replace(/\\n/g, "\n")
          .replace(/\\(["\\])/g, "$1"),
      );
  }
}

// Names and texts of the bundled lists (native-lists.mjs, native-sports.mjs), as far as the current app translates them.
const listed = ["lists", "sports"].flatMap(
  (name) =>
    JSON.parse(readFileSync(path.join(root, `macos/Harbor/Lists/${name}.json`), "utf8")).words,
);

const ownFile = path.join(out, "own.json");
const own = existsSync(ownFile) ? JSON.parse(readFileSync(ownFile, "utf8")) : {};
const tables = {};
for (const code of codes) tables[code] = (await load(`src/lib/i18n/locales/${code}.ts`)).default;

for (const word of listed) if (tables.de[word] !== undefined || own[word]) used.add(word);

const keys = [...used].sort();
const missing = [];
const stale = [];
for (const code of codes) {
  const table = {};
  for (const key of keys) {
    let found = false;
    for (const k of [key, ...FORMS.map((f) => `${key}#${f}`)]) {
      // A table that repeats the English words has no translation yet.
      const theirs = tables[code][k] === key ? undefined : tables[code][k];
      const said = own[k]?.[`${code}!`] ?? theirs ?? own[k]?.[code] ?? tables[code][k];
      if (said === undefined) continue;
      // Some locale files repeat the form's mark at the end of the words.
      const value = said.replace(/#(one|few|many)$/, "");
      if (k === key || code !== "en") found = true;
      table[k] = value;
    }
    if (!found && code !== "en") missing.push([key, code]);
  }
  const file = path.join(out, `${code}.json`);
  const text = `${JSON.stringify(table, null, 1)}\n`;
  if (existsSync(file) && readFileSync(file, "utf8") === text) continue;
  if (check) stale.push(code);
  else writeFileSync(file, text);
}

if (process.argv.includes("--golden")) {
  // A spread of real keys: plain, with words filled in, and every kind of count.
  const plural = Object.keys(tables.ru)
    .filter((k) => k.endsWith("#one"))
    .map((k) => k.slice(0, -4));
  const plain = Object.keys(tables.de)
    .filter((k) => !k.includes("{") && !k.includes("#"))
    .sort();
  const picked = [
    ...plural.sort().filter((_, i) => i % Math.ceil(plural.length / 12) === 0),
    ...plain.filter((_, i) => i % Math.ceil(plain.length / 12) === 0),
    "No such key {n}",
  ];
  const golden = { tables: {}, cases: [] };
  for (const code of codes) {
    if (code !== "en") translate.registerUiCatalog(code, tables[code]);
    golden.tables[code] = Object.fromEntries(
      picked
        .flatMap((k) => [k, ...FORMS.map((f) => `${k}#${f}`)])
        .filter((k) => tables[code][k] !== undefined)
        .map((k) => [k, tables[code][k]]),
    );
    store.setUiLanguage(code);
    if (store.getUiLanguage() !== code) throw new Error(`the language did not change to ${code}`);
    for (const key of picked) {
      const names = [...key.matchAll(/\{([A-Za-z0-9_]+)\}/g)].map((m) => m[1]);
      const counts = names.length ? [0, 1, 2, 5, 11, 12, 21, 22, 101, 111, 1.5] : [null];
      for (const n of counts) {
        const vars = Object.fromEntries(names.map((name, i) => [name, i === 0 ? n : `v${i}`]));
        golden.cases.push([code, key, vars, translate.t(key, vars)]);
      }
    }
  }
  writeFileSync(
    path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/words.json"),
    JSON.stringify(golden),
  );
  console.log(`golden: ${golden.cases.length} cases`);
}

const byKey = new Map();
for (const [key, code] of missing) byKey.set(key, [...(byKey.get(key) ?? []), code]);
console.log(`${keys.length} keys, ${codes.length} languages`);
for (const line of interpolated) console.log(`not a literal key, use {name}: ${line}`);
for (const [key, list] of byKey)
  console.log(
    `no translation (${list.length === codes.length - 1 ? "all" : list.join(" ")}): ${key}`,
  );
if (stale.length) console.log(`out of date: ${stale.join(" ")}`);
if (check && (stale.length || missing.length || interpolated.length)) process.exit(1);
