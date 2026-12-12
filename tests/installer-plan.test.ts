// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import {
  installerFileName,
  installerMode,
  resumedInstallerPhase,
  type InstallerPlatform,
} from "../src/lib/updater/installer-plan.ts";

const ENTRY = {
  version: "1.0.1",
  mac: "https://github.com/Harborofficial/Harbor/releases/download/v1.0.1-beta/Harbor_1.0.1_aarch64.dmg",
};

const MAC: InstallerPlatform = { tauri: true, mac: true };
const LINUX: InstallerPlatform = { tauri: true, mac: false };
const WEB: InstallerPlatform = { tauri: false, mac: false };

test("macOS downloads the disk image in app", () => {
  assert.equal(installerMode(ENTRY, MAC), "download");
});

test("web builds, other desktops and builds without an installer stay in the browser", () => {
  assert.equal(installerMode(ENTRY, WEB), "browser");
  assert.equal(installerMode(ENTRY, LINUX), "browser");
  assert.equal(installerMode({ version: "1.0.1" }, MAC), "browser");
});

test("reloading restores a downloaded installer instead of offering it again", () => {
  assert.equal(resumedInstallerPhase("download", true), "saved");
  assert.equal(resumedInstallerPhase("download", false), "idle");
  assert.equal(resumedInstallerPhase("browser", true), "idle");
});

test("installer file names come from the asset URL and stay filesystem safe", () => {
  assert.equal(installerFileName(ENTRY.mac), "Harbor_1.0.1_aarch64.dmg");
  assert.equal(
    installerFileName("https://example.com/download/Harbor%20Setup%3A1.0.1.exe?token=abc#frag"),
    "Harbor Setup_1.0.1.exe",
  );
  assert.equal(installerFileName("https://example.com/releases/"), "harbor-installer");
});
