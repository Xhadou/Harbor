// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";

const frontend = readFileSync(new URL("../src/lib/app-icon.ts", import.meta.url), "utf8");
const native = readFileSync(new URL("../src-tauri/src/app_icon.rs", import.meta.url), "utf8");

test("custom app icons are gated to desktop runtimes", () => {
  assert.match(frontend, /osClass\(\) === "android" \|\| osClass\(\) === "web"/);
});

test("native icon failures are returned instead of reported as success", () => {
  assert.match(native, /pub async fn set_app_icon/);
  assert.match(native, /tx\.send\(set_macos_dock_icon\(image_bytes\)\)/);
  assert.match(native, /app icon result channel closed/);
  assert.doesNotMatch(native, /if let Err\(e\) = set_macos_dock_icon/);
});
