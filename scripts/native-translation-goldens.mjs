// How the current app cuts a review into the pieces its translator takes (src/lib/review-translation.ts),
// for the Swift port to be held against.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-translation-goldens.mjs

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const src = (p) => import(pathToFileURL(path.join(root, "src", p)).href);
const { translationChunks } = await src("lib/review-translation.ts");

const long =
  "A sentence that says a little. Another, with “quotes.” And a third?  Then two spaces! ";
const cases = [
  ["", 60],
  ["Short.", 60],
  ["One.\n\nTwo.\n\n\nThree, which is somewhat longer than the others.", 60],
  ["\n\nBegins with a gap.\n\n", 60],
  [long.repeat(3), 90],
  ["wordwithoutanyspaceatall".repeat(6), 50],
  ["これは長い文です。とても良い映画でした！もう一度見たい。".repeat(3), 200],
  ["Families 👨‍👩‍👧‍👦 and flags 🇯🇵 stay whole 👍🏽. ".repeat(4), 120],
  ["Line one\nline two of the same paragraph, and on it goes until it must be cut somewhere", 40],
  [long.repeat(60), 1800],
];
const out = cases.map(([text, budget]) => ({
  text,
  budget,
  chunks: translationChunks(text, budget),
}));
writeFileSync(
  path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/translation-pieces.json"),
  JSON.stringify(out, null, 1) + "\n",
);
console.log(`${out.length} texts`);
