// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync, readdirSync } from "node:fs";

const read = (path: string) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

function registeredCommands(): Set<string> {
  const lib = read("src-tauri/src/lib.rs");
  const start = lib.indexOf("generate_handler![");
  assert.ok(start >= 0, "lib.rs registers its commands with generate_handler!");
  const block = lib.slice(start, lib.indexOf("])", start));
  const names = new Set<string>();
  for (const entry of block.slice("generate_handler![".length).split(",")) {
    const path = entry.replace(/#\[[^\]]*\]/g, "").trim();
    if (path) names.add(path.split("::").pop()!);
  }
  return names;
}

function invokedCommands(path: string): string[] {
  const source = read(path);
  const names: string[] = [];
  const call = /\binvoke(?:Port)?\s*(?:<[^()]*?>)?\(\s*"([a-z0-9_]+)"/g;
  for (const match of source.matchAll(call)) names.push(match[1]);
  return names;
}

const autosyncSources = [
  ...(
    readdirSync(new URL("../src/lib/subtitles/", import.meta.url), {
      recursive: true,
    }) as string[]
  )
    .filter((name) => /\.tsx?$/.test(name))
    .map((name) => `src/lib/subtitles/${name.replace(/\\/g, "/")}`),
  "src/views/player/hooks/use-auto-sync.ts",
  "src/views/player/hooks/use-auto-sync.helpers.ts",
  "src/views/settings/autosync-panel.tsx",
];

test("every native command Auto Sync invokes is registered with Tauri", () => {
  const registered = registeredCommands();
  const missing: string[] = [];
  let seen = 0;
  for (const path of autosyncSources) {
    for (const name of invokedCommands(path)) {
      seen += 1;
      if (!registered.has(name)) missing.push(`${path}: ${name}`);
    }
  }
  assert.ok(seen > 10, "the scan finds the Auto Sync command calls");
  assert.deepEqual(missing, []);
});

test("the drift monitor samples speech through a registered native command", () => {
  assert.deepEqual(invokedCommands("src/lib/subtitles/autosync/drift-ports.ts"), [
    "vad_speech_window",
  ]);
  assert.ok(registeredCommands().has("vad_speech_window"));
});
