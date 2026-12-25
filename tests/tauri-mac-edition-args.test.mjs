import assert from "node:assert/strict";
import test from "node:test";
import {
  addDesktopEditionArgs,
  desktopEdition,
  shouldBuildDesktopEdition,
} from "../scripts/tauri-args.mjs";

test("a desktop build or dev run on a Mac is the Mac edition", () => {
  assert.equal(shouldBuildDesktopEdition("darwin", ["dev"], {}), true);
  assert.equal(shouldBuildDesktopEdition("darwin", ["build", "--bundles", "app"], {}), true);
  assert.equal(desktopEdition("darwin"), "mac");
});

test("a desktop build or dev run on Windows is the Windows edition", () => {
  assert.equal(shouldBuildDesktopEdition("win32", ["dev"], {}), true);
  assert.equal(shouldBuildDesktopEdition("win32", ["build"], {}), true);
  assert.equal(desktopEdition("win32"), "windows");
  const args = addDesktopEditionArgs(["build"]);
  assert.deepEqual(args.slice(args.indexOf("--")), [
    "--",
    "--no-default-features",
    "--features",
    "plugins,silero-vad",
  ]);
});

test("other platforms, other commands and an explicit full edition are left alone", () => {
  assert.equal(shouldBuildDesktopEdition("linux", ["dev"], {}), false);
  assert.equal(shouldBuildDesktopEdition("darwin", ["android", "build"], {}), false);
  assert.equal(shouldBuildDesktopEdition("darwin", ["build", "--help"], {}), false);
  assert.equal(shouldBuildDesktopEdition("darwin", ["build"], { HARBOR_EDITION: "full" }), false);
  assert.equal(shouldBuildDesktopEdition("win32", ["build"], { HARBOR_EDITION: "full" }), false);
});

test("the Cargo flags go after the divider, ahead of any already there", () => {
  const config = '{"bundle":{"resources":{"resources/capstan/":null}}}';
  assert.deepEqual(addDesktopEditionArgs(["build", "--bundles", "app"]), [
    "build",
    "--config",
    config,
    "--bundles",
    "app",
    "--",
    "--no-default-features",
    "--features",
    "plugins,silero-vad",
  ]);
  assert.deepEqual(addDesktopEditionArgs(["dev", "--", "--locked", "--", "--app-flag"]), [
    "dev",
    "--config",
    config,
    "--",
    "--no-default-features",
    "--features",
    "plugins,silero-vad",
    "--locked",
    "--",
    "--app-flag",
  ]);
});
