import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

import { RUNTIME_FILES } from "../scripts/stage-vcruntime.mjs";

const read = (name) =>
  JSON.parse(readFileSync(new URL(`../src-tauri/${name}`, import.meta.url), "utf8"));

// The way Tauri lays a platform's config over the shared one (JSON Merge Patch).
function merge(target, patch) {
  if (patch === null || typeof patch !== "object" || Array.isArray(patch)) return patch;
  const base = target && typeof target === "object" && !Array.isArray(target) ? { ...target } : {};
  for (const [key, value] of Object.entries(patch)) {
    if (value === null) delete base[key];
    else base[key] = merge(base[key], value);
  }
  return base;
}

const config = merge(read("tauri.conf.json"), read("tauri.windows.conf.json"));

test("Windows has an identity of its own and installs for the current user", () => {
  assert.equal(config.identifier, "app.harbor.windows");
  assert.deepEqual(config.bundle.targets, ["nsis"]);
  assert.equal(config.bundle.windows.nsis.installMode, "currentUser");
});

test("the main window has no frame and starts black", () => {
  const main = config.app.windows.find((window) => window.label === "main");
  assert.equal(main.decorations, false);
  assert.deepEqual(main.backgroundColor, [0, 0, 0, 255]);
});

test("the player's library ships, the parts Windows leaves out do not", () => {
  const { resources } = config.bundle;
  assert.equal(resources["libmpv/libmpv-2.dll"], "libmpv-2.dll");
  // The library names it, and only a graphics card's driver would bring it.
  assert.equal(resources["libmpv/vulkan-1.dll"], "vulkan-1.dll");
  assert.equal("resources/capstan/" in resources, false);
  for (const path of Object.entries(resources).flat()) assert.doesNotMatch(path, /stream-blocker/);
});

test("Microsoft's C++ runtime ships beside harbor.exe, since a new Windows lacks it", () => {
  assert.deepEqual(RUNTIME_FILES, [
    "msvcp140.dll",
    "msvcp140_1.dll",
    "vcruntime140.dll",
    "vcruntime140_1.dll",
  ]);
  for (const name of RUNTIME_FILES) {
    assert.equal(config.bundle.resources[`vcruntime/${name}`], name);
  }
});

test("the updater and restart permissions reach Windows", () => {
  const { platforms } = read("capabilities/desktop-only.json");
  assert.ok(platforms.includes("windows"));
  assert.ok(platforms.includes("macOS"));
});
