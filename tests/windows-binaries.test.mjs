import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import test from "node:test";

import { SOURCES } from "../scripts/fetch-binaries.mjs";
import { checked, PINS } from "../scripts/windows-pins.mjs";

const read = (path) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");
const WINDOWS = "x86_64-pc-windows-msvc";
const downloads = [PINS.mpv.library, PINS.mpv.player, PINS.ffmpeg, PINS["yt-dlp"]];

test("every Windows download names one exact release and its checksum", () => {
  for (const { url, sha256 } of downloads) {
    assert.match(url, /^https:\/\/github\.com\/[^/]+\/[^/]+\/releases\/download\//);
    assert.doesNotMatch(url, /latest/);
    assert.match(sha256, /^[0-9a-f]{64}$/);
  }
});

test("Windows takes the pinned builds, the Mac still takes the newest", () => {
  assert.equal(SOURCES["yt-dlp"][WINDOWS].sha256, PINS["yt-dlp"].sha256);
  for (const name of ["ffmpeg", "ffprobe"]) {
    assert.equal(SOURCES[name][WINDOWS].url, PINS.ffmpeg.url);
    assert.equal(SOURCES[name][WINDOWS].sha256, PINS.ffmpeg.sha256);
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

test("the libraries ffmpeg.exe and ffprobe.exe share are installed beside them", () => {
  const { resources } = JSON.parse(read("src-tauri/tauri.windows.conf.json")).bundle;
  const shipped = Object.keys(resources).filter((path) => path.startsWith("binaries/ffmpeg/"));
  assert.deepEqual(
    shipped,
    PINS.ffmpeg.libraries.map((name) => `binaries/ffmpeg/${name}`),
  );
  for (const path of shipped) assert.equal(`binaries/ffmpeg/${resources[path]}`, path);
});

test("the installer carries the notices written for Windows, not the old shared file", () => {
  const { resources } = JSON.parse(read("src-tauri/tauri.windows.conf.json")).bundle;
  assert.equal(resources["THIRD-PARTY-NOTICES.txt"], null);
  assert.equal(
    resources["../src/assets/licenses/windows-app.txt"],
    "licenses/THIRD-PARTY-NOTICES.txt",
  );
});
