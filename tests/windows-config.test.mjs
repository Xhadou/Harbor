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

// The original Harbor's installer names everything "Harbor" and stops every harbor.exe. Tauri's
// template names the folder and the shortcuts after productName, and stops every program with
// our own program's name (tests on Windows: windows-beside-upstream.ps1).
test("nothing installed carries the original Harbor's names", () => {
  assert.equal(config.productName, "Loaf");
  assert.equal(config.mainBinaryName, "harbor-windows");
  assert.equal(config.bundle.publisher, "Loaf");
  assert.equal(config.app.windows.find((window) => window.label === "main").title, "Loaf");
  const mac = merge(read("tauri.conf.json"), read("tauri.macos.conf.json"));
  assert.equal(mac.productName, "Harbor");
  assert.equal(mac.mainBinaryName, undefined);
});

// Up to 1.3.2 the app was "Harbor for Windows". An installer that looked elsewhere in the
// registry would put a second app beside it (tests on Windows: windows-from-harbor.ps1).
test("an update finds the installation from before the app was called Loaf", () => {
  const { template } = config.bundle.windows.nsis;
  const text = readFileSync(new URL(`../src-tauri/${template}`, import.meta.url), "utf8");
  assert.match(text, /^!define KEPTNAME "Harbor for Windows"$/m);
  assert.match(text, /^!define UNINSTKEY "\S.*\\Uninstall\\\$\{KEPTNAME\}"$/m);
  assert.match(text, /^!define MANUKEY "Software\\\$\{KEPTNAME\}"$/m);
  assert.match(text, /^!define MANUPRODUCTKEY "\$\{MANUKEY\}\\\$\{KEPTNAME\}"$/m);
  // It is a copy of the template of this tauri-cli, whose other files it is built with.
  const cli = JSON.parse(
    readFileSync(new URL("../node_modules/@tauri-apps/cli/package.json", import.meta.url), "utf8"),
  );
  assert.ok(text.includes(`(tauri-cli ${cli.version},`), `not the template of ${cli.version}`);
});

// Tauri's template overwrites whoever has a scheme or a file type.
test("the installer claims harbor-mac:// and loaf:// alone, and no file type", () => {
  assert.deepEqual(config.plugins["deep-link"].desktop.schemes, ["harbor-mac", "loaf"]);
  assert.equal("fileAssociations" in config.bundle, false);
});

// installer/eula.txt is older than the Loaf account. The app shows its own terms at sign-in.
test("the installer shows no terms of its own", () => {
  assert.equal("licenseFile" in config.bundle, false);
});

test("the installer offers every video type the Mac app opens, by our own names only", () => {
  const { nsis } = config.bundle.windows;
  const hooks = readFileSync(
    new URL(`../src-tauri/${nsis.installerHooks}`, import.meta.url),
    "utf8",
  );
  const offered = [...hooks.matchAll(/insertmacro \$\{DO\} "(\w+)"/g)].map((match) => match[1]);
  assert.deepEqual(offered, read("tauri.conf.json").bundle.fileAssociations[0].ext);
  const code = hooks.replace(/^\s*;.*$/gm, "");
  const written = [...code.matchAll(/WriteRegStr \w+ "([^"]+)" "([^"]*)"/g)];
  assert.ok(written.length >= 4);
  for (const [, key, name] of written) {
    assert.ok(
      key.startsWith("Software\\Classes\\${HARBOR_VIDEO}") ||
        (key.endsWith("\\OpenWithProgids") && name === "${HARBOR_VIDEO}"),
      `writes ${key}`,
    );
  }
  assert.doesNotMatch(code, /APP_ASSOCIATE|HarborVideo|harbor\.exe/);
});

const keyId = (pubkey) => {
  const key = Buffer.from(Buffer.from(pubkey, "base64").toString("utf8").split("\n")[1], "base64");
  assert.equal(key.length, 42, "not a public update key");
  return key.toString("hex");
};

test("updates come from the Windows feed, and never by the Mac's key", () => {
  const { updater } = config.plugins;
  assert.deepEqual(updater.endpoints, [
    "https://github.com/Xhadou/Harbor/releases/download/win-feed/latest.json",
  ]);
  assert.equal(updater.windows.installMode, "passive");
  assert.equal(updater.dangerousInsecureTransportProtocol, undefined);
  // Stated even while there is none: left out, the shared config's key would apply.
  const { pubkey } = read("tauri.windows.conf.json").plugins.updater;
  assert.equal(typeof pubkey, "string");
  if (pubkey === "") return; // No key yet: docs/windows/RELEASING.md.
  for (const other of ["tauri.conf.json", "tauri.macos.conf.json"]) {
    assert.notEqual(keyId(pubkey), keyId(read(other).plugins.updater.pubkey), other);
  }
});

test("the main window has no frame and starts black", () => {
  const main = config.app.windows.find((window) => window.label === "main");
  assert.equal(main.decorations, false);
  assert.deepEqual(main.backgroundColor, [0, 0, 0, 255]);
});

test("the player's library ships, the parts Windows leaves out do not", () => {
  const { resources } = config.bundle;
  assert.equal(resources["libmpv/*.dll"], "");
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
