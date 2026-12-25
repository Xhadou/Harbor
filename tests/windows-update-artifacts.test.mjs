import assert from "node:assert/strict";
import { execFileSync, spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import test, { after, before } from "node:test";
import { fileURLToPath } from "node:url";

import { checkSignature, installerVersion } from "../scripts/windows-update-manifest.mjs";

const ROOT = fileURLToPath(new URL("../", import.meta.url));
const VERSION = JSON.parse(readFileSync(join(ROOT, "package.json"), "utf8")).version;
const FEED = "https://github.com/Xhadou/Harbor/releases/download/win-feed/latest.json";

let work;
let key;
let otherKey;

// Tauri's own tool, so that the keys and signatures are the real thing.
const tauri = (...args) =>
  execFileSync(process.execPath, ["scripts/tauri.mjs", ...args], { cwd: ROOT, stdio: "pipe" });

function makeKey(name) {
  const path = join(work, name);
  tauri("signer", "generate", "--ci", "-p", "", "-w", path);
  return { path, public: readFileSync(`${path}.pub`, "utf8").trim() };
}

before(() => {
  work = mkdtempSync(join(tmpdir(), "harbor-windows-update-"));
  key = makeKey("update.key");
  otherKey = makeKey("other.key");
});
after(() => rmSync(work, { recursive: true, force: true }));

const wide = (text) => Buffer.from(text, "utf16le");
const setup = (product, version) =>
  Buffer.concat([
    Buffer.from("MZ stub "),
    wide(`ProductName\0\0${product}\0\0ProductVersion\0${version}\0\0`),
    Buffer.from("NullsoftInst payload"),
  ]);
const program = (publicKey, feed = FEED) => Buffer.from(`MZ ${feed} text ${publicKey} more`);

/** What GitHub's download unpacks to, and a config that names the key. */
function run({
  installer = setup("Harbor for Windows", VERSION),
  exe = program(key.public),
  configured = key.public,
  signWith = key.path,
  notes,
}) {
  const folder = mkdtempSync(join(work, "download "));
  mkdirSync(join(folder, "bundle", "nsis"), { recursive: true });
  writeFileSync(
    join(folder, "bundle/nsis", `Harbor for Windows_${VERSION}_x64-setup.exe`),
    installer,
  );
  writeFileSync(join(folder, "harbor-windows.exe"), exe);
  const config = join(folder, "config.json");
  const updater = { pubkey: configured, endpoints: [FEED] };
  writeFileSync(config, JSON.stringify({ plugins: { updater } }));
  const args = ["scripts/windows-update-artifacts.sh", folder];
  if (notes) {
    writeFileSync(join(folder, "notes.md"), notes);
    args.push(join(folder, "notes.md"));
  }
  const out = join(folder, "out");
  const result = spawnSync("sh", args, {
    cwd: ROOT,
    encoding: "utf8",
    env: {
      ...process.env,
      HARBOR_WINDOWS_UPDATER_KEY: signWith,
      HARBOR_WINDOWS_CONFIG: config,
      HARBOR_WINDOWS_OUT: out,
    },
  });
  return { ...result, out };
}

test("a release gets its installer, a signature the app accepts, and the feed", () => {
  const { status, stderr, out } = run({ notes: "- First.\n" });
  assert.equal(status, 0, stderr);
  const name = `harbor-v${VERSION}-windows-x64.exe`;
  const feed = JSON.parse(readFileSync(join(out, "latest.json"), "utf8"));
  assert.equal(feed.version, VERSION);
  assert.equal(feed.notes, "- First.");
  assert.deepEqual(Object.keys(feed.platforms), ["windows-x86_64-nsis", "windows-x86_64"]);
  for (const entry of Object.values(feed.platforms)) {
    assert.equal(
      entry.url,
      `https://github.com/Xhadou/Harbor/releases/download/win-v${VERSION}/${name}`,
    );
    checkSignature(readFileSync(join(out, name)), entry.signature, key.public);
  }
});

test("a signature is refused for other bytes and for another key", () => {
  const file = join(work, "signed.exe");
  writeFileSync(file, "one");
  tauri("signer", "sign", "-f", key.path, "-p", "", file);
  const signature = readFileSync(`${file}.sig`, "utf8");
  checkSignature(Buffer.from("one"), signature, key.public);
  assert.throws(() => checkSignature(Buffer.from("two"), signature, key.public), /does not belong/);
  assert.throws(
    () => checkSignature(Buffer.from("one"), signature, otherKey.public),
    /another key/,
  );
});

test("nothing is signed that could strand the people who install it", () => {
  const refused = (options, reason) => {
    const { status, stderr } = run(options);
    assert.notEqual(status, 0, `expected a refusal: ${reason}`);
    assert.match(stderr, reason);
  };
  refused({ configured: "" }, /has no update key yet/);
  refused({ exe: program("") }, /could never update again/);
  refused({ exe: program(key.public, "https://example.com/latest.json") }, /does not look/);
  refused(
    {
      exe: Buffer.concat([
        program(key.public),
        Buffer.from("releases/latest/download/latest.json"),
      ]),
    },
    /Mac's updates/,
  );
  refused({ signWith: otherKey.path }, /another key than the app accepts/);
  refused({ signWith: join(work, "missing.key") }, /No Windows update key/);
  refused({ installer: setup("Harbor", VERSION) }, /installer of "Harbor"/);
  refused({ installer: setup("Harbor for Windows", "0.0.1") }, /this checkout is/);
  refused({ installer: Buffer.from("<html>") }, /not a Windows program/);
});

test("the version is read from the installer itself", () => {
  assert.equal(installerVersion(setup("Harbor for Windows", "1.2.3")), "1.2.3");
  assert.throws(() => installerVersion(setup("Harbor for Windows", "")), /a version of/);
});
