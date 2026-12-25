import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import test from "node:test";

/** Which of these fields travel in the readable settings section, as asked on `os`. */
function travelling(os: string, fields: string[]): string[] {
  const code = `
    globalThis.localStorage = { getItem: (k) => (k === "dev.os" ? ${JSON.stringify(os)} : null) };
    const { isPlainSyncedSetting } = await import("./src/lib/layout-sync/settings-fields.ts");
    console.log(JSON.stringify(${JSON.stringify(fields)}.filter(isPlainSyncedSetting)));`;
  const out = execFileSync(
    process.execPath,
    [
      "--no-warnings",
      "--experimental-loader",
      "./scripts/node-test-loader.mjs",
      "--input-type=module",
      "-e",
      code,
    ],
    { cwd: new URL("..", import.meta.url), encoding: "utf8" },
  );
  return JSON.parse(out) as string[];
}

const FOLDERS = ["playerDiskCacheDir", "playerSmartDirs"];

test("a Mac's folders stay off a Windows PC, and a PC's off the Mac", () => {
  assert.deepEqual(travelling("windows", [...FOLDERS, "autoSkipIntro", "hotkeys"]), [
    "autoSkipIntro",
    "hotkeys",
  ]);
  assert.deepEqual(travelling("macos", FOLDERS), FOLDERS, "the Mac app is as it was");
});

test("what belongs to one computer stays on it", () => {
  const own = ["closeToTray", "trayAlwaysOnTop", "fullscreenMode", "mpvHwdec", "audioDevice"];
  assert.deepEqual(travelling("windows", own), []);
});
