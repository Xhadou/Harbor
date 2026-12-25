// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { releaseFiles } from "../scripts/mac-release-check.mjs";
import { discoverGithubUpdate } from "../src/lib/updater/github-update.ts";
import { parseGithubRelease } from "../src/lib/updater/github-release-format.ts";

// What the React apps already out make of a release that holds both editions: they read GitHub's
// list with these same functions, so a Swift file they took would replace the app with the other.

const files = (tag: string, names: string[]) => ({
  tag_name: tag,
  assets: names.map((name, i) => ({
    name,
    browser_download_url: `https://github.com/Xhadou/Harbor/releases/download/${tag}/${name}`,
    size: i + 1,
  })),
});

const { swift, react } = releaseFiles("1.1.0");
const names = [swift, react]
  .flatMap((edition) => [...Object.values(edition), `${edition.archive}.sig`])
  .sort();
const both = files("v1.1.0", names);
const others = [
  files("ios-v9.0.0", ["harbor-ios-v9.0.0.ipa", "Harbor.ipa"]),
  files("win-v9.0.0", ["harbor-v9.0.0-windows-x64.exe", "harbor-v9.0.0-windows-x64.msi"]),
  files("tv-v9.0.0", ["harbor-tv-v9.0.0.apk"]),
];

async function offered(releases: unknown[]) {
  const before = globalThis.fetch;
  globalThis.fetch = async () => new Response(JSON.stringify(releases));
  try {
    return await discoverGithubUpdate("1.0.55", "darwin-aarch64");
  } finally {
    globalThis.fetch = before;
  }
}

test("an app already out takes React's image and the size of React's archive", async () => {
  const sizeOf = (name: string) => both.assets.find((asset) => asset.name === name)!.size;
  for (const assets of [both.assets, [...both.assets].reverse()]) {
    const update = await offered([...others, { ...both, assets }]);
    assert.equal(update?.version, "1.1.0");
    assert.equal(update?.url.split("/").at(-1), react.image);
    assert.equal(update?.size, sizeOf(react.archive));
    assert.equal(
      parseGithubRelease({ ...both, assets })
        ?.mac?.split("/")
        .at(-1),
      react.image,
    );
  }
});

test("a release with Swift's files alone is no update for it", async () => {
  assert.equal(await offered([files("v1.1.0", Object.values(swift))]), null);
});

test("releases of the iPhone, Windows and TV apps are not taken for the Mac's", async () => {
  assert.equal(await offered(others), null);
  for (const release of others) assert.equal(parseGithubRelease(release), null);
});
