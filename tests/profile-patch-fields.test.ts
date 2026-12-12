// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readdirSync, readFileSync, statSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { join, relative } from "node:path";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";

// PATCH /social/me/profile stores only these keys; the service ignores every other one without
// an error, so a client that sends more looks saved while nothing persists.
const ACCEPTED_KEYS = [
  "alias",
  "displayName",
  "slogan",
  "description",
  "location",
  "pronouns",
  "presence",
  "watching",
  "private",
  "shareActivity",
  "friendsVisibility",
  "statLayout",
  "cardLayout",
];

// Sent by the profile favourites, which are hidden while PROFILE_UNSUPPORTED_PARTS is false.
// The service does not store them yet. Delete this entry together with that feature.
const HIDDEN_UNSTORED: Record<string, string[]> = {
  "src/views/profile/use-favorites.ts": ["favorites", "clearFavorites"],
};

const repo = new URL("..", import.meta.url).pathname;

function sourceFiles(dir: string): string[] {
  const out: string[] = [];
  for (const name of readdirSync(dir)) {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) {
      if (name !== "locales") out.push(...sourceFiles(path));
    } else if (/\.tsx?$/.test(name)) out.push(path);
  }
  return out;
}

function serverKeys(): string[] {
  const service = readFileSync(join(repo, "service/src/social.ts"), "utf8");
  const start = service.indexOf("async function patchProfile(");
  const end = service.indexOf("\nasync function ", start + 1);
  assert.ok(start > 0 && end > start, "patchProfile was not found in service/src/social.ts");
  const text = service.slice(start, end);
  const keys = new Set<string>();
  for (const list of text.matchAll(/\[((?:\s*"\w+",?)+)\s*\]\.map/g))
    for (const key of list[1].matchAll(/"(\w+)"/g)) keys.add(key[1]);
  for (const match of text.matchAll(/\btext\("(\w+)"/g)) keys.add(match[1]);
  for (const match of text.matchAll(/\bbody\.(\w+)/g)) keys.add(match[1]);
  for (const match of text.matchAll(/"(\w+)" in body/g)) keys.add(match[1]);
  return [...keys].sort();
}

/** The text of the balanced bracket pair that opens at `open`, brackets included. */
function balanced(source: string, open: number): string {
  const closing = { "{": "}", "(": ")", "[": "]" } as Record<string, string>;
  let depth = 0;
  for (let i = open; i < source.length; i += 1) {
    const ch = source[i];
    if (ch === '"' || ch === "'" || ch === "`") {
      for (i += 1; i < source.length && source[i] !== ch; i += 1) if (source[i] === "\\") i += 1;
    } else if (closing[ch]) depth += 1;
    else if (ch === "}" || ch === ")" || ch === "]") {
      depth -= 1;
      if (depth === 0) return source.slice(open, i + 1);
    }
  }
  throw new Error("unbalanced brackets");
}

/** The keys of an object literal, or null when it is anything else (a variable, a call). */
function literalKeys(expression: string): string[] | null {
  const text = expression.trim();
  if (!text.startsWith("{")) return null;
  const inner = text.slice(1, -1);
  const keys: string[] = [];
  let depth = 0;
  let segment = "";
  const flush = () => {
    const piece = segment.trim();
    segment = "";
    if (!piece) return;
    const key = /^["']?([A-Za-z_$][\w$]*)["']?\s*(?::|$)/.exec(piece);
    keys.push(key ? key[1] : `<${piece.slice(0, 20)}>`);
  };
  for (let i = 0; i < inner.length; i += 1) {
    const ch = inner[i];
    if (ch === '"' || ch === "'" || ch === "`") {
      const from = i;
      for (i += 1; i < inner.length && inner[i] !== ch; i += 1) if (inner[i] === "\\") i += 1;
      segment += inner.slice(from, i + 1);
    } else if (ch === "{" || ch === "(" || ch === "[") {
      depth += 1;
      segment += ch;
    } else if (ch === "}" || ch === ")" || ch === "]") {
      depth -= 1;
      segment += ch;
    } else if (ch === "," && depth === 0) flush();
    else segment += ch;
  }
  flush();
  return keys;
}

/** The third argument of a call whose first argument is a literal /me/profile path. */
function argumentAfter(source: string, from: number, skip: number): string {
  const open = source.indexOf("(", from);
  const args = balanced(source, open).slice(1, -1);
  const parts: string[] = [];
  let depth = 0;
  let current = "";
  for (let i = 0; i < args.length; i += 1) {
    const ch = args[i];
    if (ch === '"' || ch === "'" || ch === "`") {
      const start = i;
      for (i += 1; i < args.length && args[i] !== ch; i += 1) if (args[i] === "\\") i += 1;
      current += args.slice(start, i + 1);
    } else if (ch === "{" || ch === "(" || ch === "[") {
      depth += 1;
      current += ch;
    } else if (ch === "}" || ch === ")" || ch === "]") {
      depth -= 1;
      current += ch;
    } else if (ch === "," && depth === 0) {
      parts.push(current);
      current = "";
    } else current += ch;
  }
  parts.push(current);
  return parts[skip] ?? "";
}

type Payload = { file: string; keys: string[] | null; at: string };

function clientPayloads(): { files: string[]; payloads: Payload[] } {
  const files: string[] = [];
  const payloads: Payload[] = [];
  for (const path of sourceFiles(join(repo, "src"))) {
    const source = readFileSync(path, "utf8");
    if (!source.includes("me/profile")) continue;
    const file = relative(repo, path);
    files.push(file);
    // socialPatch("/social/me/profile", { ... })
    for (const match of source.matchAll(/socialPatch(?:<[^>(]*>)?\(\s*"\/social\/me\/profile"/g)) {
      const body = argumentAfter(source, match.index, 1);
      payloads.push({ file, keys: literalKeys(body), at: `socialPatch ${body.slice(0, 40)}` });
    }
    // mutate("/me/profile", "PATCH", { ... })
    for (const match of source.matchAll(/\bmutate\(\s*"\/me\/profile"\s*,\s*"PATCH"/g)) {
      const body = argumentAfter(source, match.index, 2);
      payloads.push({ file, keys: literalKeys(body), at: `mutate ${body.slice(0, 40)}` });
    }
    // fetch(url, { method: "PATCH", body: JSON.stringify({ ... }) })
    if (/method:\s*"PATCH"/.test(source)) {
      for (const match of source.matchAll(/JSON\.stringify\(/g)) {
        const body = balanced(source, match.index + "JSON.stringify".length).slice(1, -1);
        payloads.push({ file, keys: literalKeys(body), at: `JSON.stringify ${body.slice(0, 40)}` });
      }
    }
  }
  return { files, payloads };
}

test("the keys this test treats as accepted are the ones the service's patchProfile reads", () => {
  assert.deepEqual(serverKeys(), [...ACCEPTED_KEYS].sort());
});

test("every profile PATCH the client can make sends only keys the service stores", () => {
  const { files, payloads } = clientPayloads();
  const problems: string[] = [];
  const checked = new Set<string>();
  for (const { file, keys, at } of payloads) {
    const exception = HIDDEN_UNSTORED[file];
    if (exception) continue;
    if (!keys) {
      problems.push(`${file}: the payload is not an object literal (${at})`);
      continue;
    }
    checked.add(file);
    for (const key of keys)
      if (!ACCEPTED_KEYS.includes(key)) problems.push(`${file}: sends "${key}" (${at})`);
  }
  assert.deepEqual(problems, []);
  assert.deepEqual(
    files.sort(),
    [
      "src/lib/account/name-sync.ts",
      "src/lib/social/presence.ts",
      "src/lib/social/privacy.ts",
      "src/lib/social/watch-presence.ts",
      "src/views/profile/hero-stats-picker.tsx",
      "src/views/profile/profile-api.ts",
      "src/views/profile/profile-cards-picker.tsx",
      "src/views/profile/profile.tsx",
      "src/views/profile/use-favorites.ts",
    ],
    "a file now writes to /me/profile; add it here once its payload keys are checked below",
  );
  for (const file of files)
    if (!HIDDEN_UNSTORED[file]) assert.ok(checked.has(file), `${file}: no payload was found`);
});

test("the hidden unstored exceptions are still in the files they name", () => {
  for (const [file, keys] of Object.entries(HIDDEN_UNSTORED)) {
    const source = readFileSync(join(repo, file), "utf8");
    assert.ok(source.includes("me/profile"), `${file} no longer writes to /me/profile`);
    for (const key of keys) assert.ok(source.includes(key), `${file} no longer sends ${key}`);
    assert.ok(!keys.some((key) => ACCEPTED_KEYS.includes(key)));
  }
});
