import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import test from "node:test";

import { SOURCES } from "../scripts/fetch-binaries.mjs";
import { packageUrl } from "../scripts/msys2.mjs";
import { exportedNames, importedNames, unmetLibraries } from "../scripts/pe.mjs";
import { checked, PINS } from "../scripts/windows-pins.mjs";

const read = (path) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");
const WINDOWS = "x86_64-pc-windows-msvc";
const { packages, repository, absent } = PINS.msys2;

/** A small library: what it exports, and what it takes from others. */
function library(exported, imported = {}) {
  const file = Buffer.alloc(4096);
  let end = 0x400;
  const put = (size) => {
    const at = end;
    end += size;
    return at;
  };
  const word = (value) => {
    const at = put(value.length + 1);
    file.write(value, at, "latin1");
    return at;
  };
  file.writeUInt32LE(0x40, 0x3c);
  file.write("PE\0\0", 0x40, "latin1");
  file.writeUInt16LE(1, 0x46);
  file.writeUInt16LE(240, 0x54);
  file.writeUInt16LE(0x20b, 0x58);
  // One section that lies at the same place in the file and in memory.
  const section = 0x58 + 240;
  for (const [at, value] of [
    [12, 0x400],
    [16, 3072],
    [20, 0x400],
  ]) {
    file.writeUInt32LE(value, section + at);
  }
  const table = put(40);
  const names = put(4 * exported.length);
  exported.forEach((name, i) => file.writeUInt32LE(word(name), names + i * 4));
  file.writeUInt32LE(exported.length, table + 24);
  file.writeUInt32LE(names, table + 32);
  file.writeUInt32LE(table, 0x58 + 112);
  const wanted = Object.entries(imported);
  const list = put(20 * (wanted.length + 1));
  wanted.forEach(([name, functions], i) => {
    const entries = put(8 * (functions.length + 1));
    functions.forEach((f, j) =>
      file.writeBigUInt64LE(
        typeof f === "number" ? (1n << 63n) | BigInt(f) : BigInt(word(`\0\0${f}`)),
        entries + j * 8,
      ),
    );
    file.writeUInt32LE(entries, list + i * 20);
    file.writeUInt32LE(word(name), list + i * 20 + 12);
  });
  file.writeUInt32LE(list, 0x58 + 120);
  return file;
}

test("every Windows download names one exact release and its checksum", () => {
  for (const { name, version, sha256, files } of packages) {
    assert.match(name, /^mingw-w64-ucrt-x86_64-/);
    assert.match(version, /-\d+(\.\d+)?$/);
    assert.match(sha256, /^[0-9a-f]{64}$/);
    assert.ok(files.length);
  }
  assert.equal(
    packageUrl(repository, { name: "mingw-w64-ucrt-x86_64-mpv", version: "0.42.0-2" }),
    "https://repo.msys2.org/mingw/ucrt64/mingw-w64-ucrt-x86_64-mpv-0.42.0-2-any.pkg.tar.zst",
  );
  const { url, sha256 } = PINS["yt-dlp"];
  assert.match(
    url,
    /^https:\/\/github\.com\/yt-dlp\/yt-dlp\/releases\/download\/[\d.]+\/yt-dlp\.exe$/,
  );
  assert.match(sha256, /^[0-9a-f]{64}$/);
});

test("mpv and ffmpeg are there once, and no library comes from two packages", () => {
  const files = packages.flatMap((entry) => entry.files).map((name) => name.toLowerCase());
  assert.equal(new Set(files).size, files.length);
  for (const name of ["libmpv-2.dll", "mpv.exe", "ffmpeg.exe", "ffprobe.exe", "vulkan-1.dll"]) {
    assert.ok(files.includes(name), name);
  }
});

test("no part that reads discs or decodes LCEVC is among them", () => {
  const files = packages.flatMap((entry) => entry.files);
  for (const name of files) assert.doesNotMatch(name, /dvd|css|lcevc/i);
  assert.deepEqual(absent, ["libdvdnav-4.dll", "libdvdread-8.dll"]);
});

test("Windows takes the pinned yt-dlp, the Mac still takes the newest", () => {
  assert.equal(SOURCES["yt-dlp"][WINDOWS].sha256, PINS["yt-dlp"].sha256);
  for (const name of ["ffmpeg", "ffprobe"]) {
    assert.deepEqual(SOURCES[name]["aarch64-apple-darwin"], {
      kind: "evermeet",
      infoName: name,
      member: name,
    });
  }
  assert.deepEqual(SOURCES["yt-dlp"]["aarch64-apple-darwin"], {
    kind: "raw",
    url: "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos",
  });
});

test("a file with another checksum is refused", () => {
  const bytes = Buffer.from("a build");
  const sha256 = createHash("sha256").update(bytes).digest("hex");
  assert.equal(checked(bytes, sha256), bytes);
  assert.throws(() => checked(Buffer.from("another build"), sha256), /checksum mismatch/);
});

test("what a library offers and what it asks for can be read", () => {
  const file = library(["mpv_create", "mpv_free"], { "a.dll": ["one", 7, "two"], "b.dll": [] });
  assert.deepEqual(exportedNames(file), ["mpv_create", "mpv_free"]);
  assert.deepEqual(
    [...importedNames(file)],
    [
      ["a.dll", ["one", "two"]],
      ["b.dll", []],
    ],
  );
  assert.throws(() => exportedNames(Buffer.alloc(256)), /not a Windows library/);
});

test("a missing library is noticed, and one that nothing asks for", () => {
  const files = new Map([
    ["player.dll", library([], { "Codec.dll": ["open"], "KERNEL32.dll": ["Sleep"] })],
    ["codec.dll", library(["open"], { "zip.dll": ["inflate"], "api-ms-win-crt-l1.dll": ["free"] })],
    ["left-over.dll", library([])],
  ]);
  assert.deepEqual(unmetLibraries(files, ["player.dll"], ["kernel32.dll"]), {
    missing: ["codec.dll needs zip.dll"],
    unused: ["left-over.dll"],
  });
});

test("every library is installed beside harbor.exe", () => {
  const { resources } = JSON.parse(read("src-tauri/tauri.windows.conf.json")).bundle;
  assert.equal(resources["libmpv/*.dll"], "");
  assert.equal(resources["binaries/mpv-x86_64-pc-windows-msvc.exe"], "mpv.exe");
});

test("the installer carries the notices written for Windows, not the old shared file", () => {
  const { resources } = JSON.parse(read("src-tauri/tauri.windows.conf.json")).bundle;
  assert.equal(resources["THIRD-PARTY-NOTICES.txt"], null);
  assert.equal(
    resources["../src/assets/licenses/windows-app.txt"],
    "licenses/THIRD-PARTY-NOTICES.txt",
  );
});
