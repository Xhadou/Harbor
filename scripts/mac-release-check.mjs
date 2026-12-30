#!/usr/bin/env node
// Whether a folder holds a whole Mac release, ready to be uploaded.
//
//   node scripts/mac-release-check.mjs FOLDER
//
// The file names are the ones the apps already out rely on
// (docs/superpowers/specs/2026-12-26-two-mac-editions-design.md). mac-release.sh ends with this.

import { execFileSync, spawnSync } from "node:child_process";
import { createHash, createPublicKey, verify } from "node:crypto";
import {
  createReadStream,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
} from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const APP = "Harbor.app";
const BUNDLE_ID = "app.harbor.mac";
const DOWNLOADS = "https://github.com/Xhadou/Harbor/releases/download";

// Names only a build with development switches has in its program, as in check-package.py.
const DEVELOPMENT = ["HARBOR_DEVELOPMENT_BUILD", "HARBOR_DEV_DRIVE"];

/** What the files on the release `version` are called (as mac-edition.sh has them). */
export function releaseFiles(version) {
  return {
    image: "Harbor.dmg",
    archive: `harbor-v${version}-macos-arm64.app.tar.gz`,
    // This app's, and the one the React app reads, which it takes this app from.
    feeds: ["latest-swift.json", "latest.json"],
    source: "Harbor-source.tar",
  };
}

/** Every file of it. */
export function releaseNames(version) {
  const { image, archive, feeds, source } = releaseFiles(version);
  return [image, archive, `${archive}.sig`, ...feeds, source];
}

const lines = (text) => Buffer.from(text.trim(), "base64").toString("utf8").split(/\r?\n/);

async function blake2b(file) {
  const hash = createHash("blake2b512");
  for await (const part of createReadStream(file)) hash.update(part);
  return hash.digest();
}

/** Checks a file's updater signature as the apps do (minisign over its BLAKE2b digest). */
export async function signatureIsGood(file, signature, publicKey) {
  const key = Buffer.from(lines(publicKey)[1] ?? "", "base64");
  const [, own = "", comment = "", whole = ""] = lines(signature);
  const signed = Buffer.from(own, "base64");
  if (key.length !== 42 || signed.length !== 74 || signed.toString("latin1", 0, 2) !== "ED")
    return false;
  if (!key.subarray(2, 10).equals(signed.subarray(2, 10))) return false;
  const ed25519 = createPublicKey({
    key: Buffer.concat([Buffer.from("302a300506032b6570032100", "hex"), key.subarray(10)]),
    format: "der",
    type: "spki",
  });
  const bytes = signed.subarray(10);
  const said = Buffer.from(comment.replace(/^trusted comment: /, ""));
  return (
    verify(null, Buffer.concat([bytes, said]), ed25519, Buffer.from(whole, "base64")) &&
    verify(null, await blake2b(file), ed25519, bytes)
  );
}

function fail(message) {
  throw new Error(message);
}

function signer(target) {
  execFileSync("codesign", ["--verify", "--deep", "--strict", target]);
  const told = spawnSync("codesign", ["-dvv", target], { encoding: "utf8" }).stderr;
  return /^TeamIdentifier=(?!not set)(.+)$/m.exec(told)?.[1] ?? fail(`${target} is signed ad hoc`);
}

function checkApp(app, version, source) {
  const plist = path.join(app, "Contents/Info.plist");
  const info = JSON.parse(
    execFileSync("plutil", ["-convert", "json", "-o", "-", plist], { encoding: "utf8" }),
  );
  const want = {
    CFBundleIdentifier: BUNDLE_ID,
    CFBundleShortVersionString: version,
    CFBundleName: path.basename(APP, ".app"),
    HarborEdition: "swift",
  };
  for (const [key, value] of Object.entries(want))
    if (info[key] !== value) fail(`the app's ${key} is ${info[key]}, not ${value}`);
  const test = Object.keys(info).find((key) => key.startsWith("HarborUpdate"));
  if (test) fail(`the app follows a test feed (${test})`);

  const programs = path.join(app, "Contents/MacOS");
  for (const name of readdirSync(programs)) {
    const program = readFileSync(path.join(programs, name));
    const found = DEVELOPMENT.find((word) => program.includes(word));
    if (found) fail(`${name} reads development switches (${found})`);
  }
  const notices = path.join(app, "Contents/Resources/licenses/THIRD-PARTY-NOTICES.txt");
  if (!existsSync(notices) || !readFileSync(notices, "utf8").includes(source))
    fail(`the app's notices don't name ${source}`);
  return signer(app);
}

async function checkFiles(folder, work, files, version, publicKey) {
  const at = (name) => path.join(folder, name);

  const signature = readFileSync(at(`${files.archive}.sig`), "utf8").trim();
  for (const name of files.feeds) {
    const feed = JSON.parse(readFileSync(at(name), "utf8"));
    if (feed.version !== version) fail(`${name} is for ${feed.version}, not ${version}`);
    for (const platform of ["darwin-aarch64-app", "darwin-aarch64"]) {
      const entry = feed.platforms?.[platform];
      if (entry?.url !== `${DOWNLOADS}/v${version}/${files.archive}`)
        fail(`${name} points to ${entry?.url}`);
      if (entry.signature !== signature) fail(`${name} has another signature than the archive`);
    }
  }
  if (!(await signatureIsGood(at(files.archive), signature, publicKey)))
    fail(`${files.archive} is not signed with the key the apps trust`);

  const unpacked = path.join(work, "archive");
  const mounted = path.join(work, "image");
  mkdirSync(unpacked);
  mkdirSync(mounted);
  execFileSync("tar", ["-xzf", at(files.archive), "-C", unpacked]);
  const team = checkApp(path.join(unpacked, APP), version, files.source);

  if (signer(at(files.image)) !== team) fail(`${files.image} is signed by someone else`);
  const quiet = ["-readonly", "-nobrowse", "-noautoopen", "-quiet", "-mountpoint", mounted];
  execFileSync("hdiutil", ["attach", at(files.image), ...quiet]);
  try {
    const shown = readdirSync(mounted).filter((name) => !name.startsWith("."));
    if (shown.sort().join() !== ["Applications", APP].join())
      fail(`${files.image} holds ${shown.join(", ")}`);
    execFileSync("diff", ["-rq", path.join(unpacked, APP), path.join(mounted, APP)], {
      stdio: "inherit",
    });
  } finally {
    execFileSync("hdiutil", ["detach", mounted, "-quiet"]);
  }

  const top = path.basename(files.source, ".tar");
  const inside = execFileSync("tar", ["-tf", at(files.source)], {
    encoding: "utf8",
    maxBuffer: 1 << 26,
  }).split("\n");
  for (const part of ["README.txt", "rust/", `harbor/harbor-${version}.tar.gz`])
    if (!inside.some((name) => name.startsWith(`${top}/${part}`)))
      fail(`${files.source} has no ${part}`);
}

export async function checkRelease(folder) {
  const read = (file) => JSON.parse(readFileSync(path.join(root, file), "utf8"));
  const { version } = read("package.json");
  const publicKey = read("src-tauri/tauri.macos.conf.json").plugins.updater.pubkey;
  const wanted = releaseNames(version);
  const there = readdirSync(folder).filter((name) => name !== ".DS_Store");
  const missing = wanted.filter((name) => !there.includes(name));
  const extra = there.filter((name) => !wanted.includes(name));
  if (missing.length) fail(`missing: ${missing.join(", ")}`);
  if (extra.length) fail(`not part of a release: ${extra.join(", ")}`);

  const work = mkdtempSync(path.join(tmpdir(), "mac-release-"));
  try {
    await checkFiles(folder, work, releaseFiles(version), version, publicKey);
    console.log(`[release] ${version}: files, signatures and feeds are in order`);
  } finally {
    rmSync(work, { recursive: true, force: true });
  }
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  if (!process.argv[2]) {
    console.error("usage: node scripts/mac-release-check.mjs FOLDER");
    process.exit(1);
  }
  await checkRelease(path.resolve(process.argv[2])).catch((error) => {
    console.error(`[release] ${error.message}`);
    process.exit(1);
  });
}
