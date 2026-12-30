// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { releaseFiles, releaseNames } from "../scripts/mac-release-check.mjs";
import { discoverGithubUpdate } from "../src/lib/updater/github-update.ts";
import { parseGithubRelease } from "../src/lib/updater/github-release-format.ts";

// What the React app, which ended with 1.1.4, makes of a release: it reads GitHub's list with these
// same functions, and only when they find an update does it ask latest.json, which brings it to
// the app that took its place.

const files = (tag: string, names: string[]) => ({
  tag_name: tag,
  assets: names.map((name, i) => ({
    name,
    browser_download_url: `https://github.com/Xhadou/Harbor/releases/download/${tag}/${name}`,
    size: i + 1,
  })),
});

const { archive } = releaseFiles("1.1.5");
const release = files("v1.1.5", releaseNames("1.1.5").sort());
const others = [
  files("ios-v9.0.0", ["harbor-ios-v9.0.0.ipa", "Harbor.ipa"]),
  files("win-v9.0.0", ["harbor-v9.0.0-windows-x64.exe", "harbor-v9.0.0-windows-x64.msi"]),
  files("tv-v9.0.0", ["harbor-tv-v9.0.0.apk"]),
];

async function offered(releases: unknown[]) {
  const before = globalThis.fetch;
  globalThis.fetch = async () => new Response(JSON.stringify(releases));
  try {
    return await discoverGithubUpdate("1.1.4", "darwin-aarch64");
  } finally {
    globalThis.fetch = before;
  }
}

test("the React app takes a release for its next version", async () => {
  const size = release.assets.find((asset) => asset.name === archive)!.size;
  for (const assets of [release.assets, [...release.assets].reverse()]) {
    const update = await offered([...others, { ...release, assets }]);
    assert.equal(update?.version, "1.1.5");
    assert.equal(update?.size, size);
    // Its other way out, by hand, is the release's page: the image is not one it knows.
    assert.equal(update?.url, "https://github.com/Xhadou/Harbor/releases/tag/v1.1.5");
  }
});

test("its feed is on every release, beside this app's own", () => {
  const names = releaseNames("1.1.5");
  for (const feed of ["latest.json", "latest-swift.json"]) assert.ok(names.includes(feed));
});

test("releases of the iPhone, Windows and TV apps are not taken for the Mac's", async () => {
  assert.equal(await offered(others), null);
  for (const other of others) assert.equal(parseGithubRelease(other), null);
});
