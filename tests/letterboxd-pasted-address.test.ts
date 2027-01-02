// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync, readdirSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import "./_localstorage-stub.ts";
import { loadInstalled, isAddonEnabled, setAddonEnabled } from "../src/lib/addon-store.ts";
import {
  installStremboxd,
  loadLetterboxdWatchlist,
  removeStremboxd,
  stremboxdAddons,
} from "../src/lib/stremboxd/addon.ts";

// Stremboxd only lets another app use an address its user got from stremboxd.com, as a plain
// Stremio addon. Nothing here goes to their server: every address is a stand-in.

const BASE = "https://stand-in.invalid/abc";

const manifest = (catalogs: string[], id = "community.stremboxd") => ({
  id,
  name: "Stremboxd",
  version: "1.0.0",
  resources: ["catalog"],
  types: ["movie"],
  catalogs: catalogs.map((c) => ({ id: c, type: "movie", name: c })),
});

function standIn(answers: Record<string, unknown>): string[] {
  const asked: string[] = [];
  (globalThis as { fetch: unknown }).fetch = async (input: unknown) => {
    const url = String(input);
    asked.push(url);
    if (!(url in answers)) return new Response("no", { status: 404 });
    return new Response(JSON.stringify(answers[url]), { status: 200 });
  };
  return asked;
}

test("no source file names Stremboxd's own server", () => {
  const root = new URL("../src/", import.meta.url);
  const naming = (readdirSync(root, { recursive: true }) as string[])
    .filter((file) => /\.(ts|tsx|js)$/.test(file))
    .filter((file) => readFileSync(new URL(file, root), "utf8").includes("api.stremboxd"));
  assert.deepEqual(naming, []);
});

test("a pasted Stremboxd address installs as an ordinary addon and can be removed", async () => {
  localStorage.clear();
  const url = `${BASE}/manifest.json`;
  const asked = standIn({ [url]: manifest(["letterboxd-watchlist"]) });
  setAddonEnabled(url, false);

  await installStremboxd(`stremio://stand-in.invalid/abc/manifest.json`);

  assert.deepEqual(asked, [url]);
  assert.deepEqual(
    loadInstalled().map((a) => [a.id, a.transportUrl]),
    [["community.stremboxd", url]],
  );
  assert.equal(isAddonEnabled(url), true, "a switched-off copy is switched on again");

  const found = stremboxdAddons(
    loadInstalled().map((a) => ({ manifest: a.manifest!, transportUrl: a.transportUrl })),
  );
  assert.equal(found.length, 1);
  await removeStremboxd(found);
  assert.deepEqual(loadInstalled(), []);
});

test("an address of another addon is refused and nothing is installed", async () => {
  localStorage.clear();
  standIn({ [`${BASE}/manifest.json`]: manifest(["x"], "community.other") });

  await assert.rejects(installStremboxd(`${BASE}/manifest.json`), /isn't a Stremboxd address/);
  assert.deepEqual(loadInstalled(), []);
});

test("the watchlist is the addon's catalogue whose id contains watchlist", async () => {
  const asked = standIn({
    [`${BASE}/catalog/movie/my-watchlist.json`]: {
      metas: [{ id: "tt1", type: "movie", name: "One" }],
    },
  });
  const addon = {
    manifest: manifest(["popular", "my-watchlist"]),
    transportUrl: `${BASE}/manifest.json`,
  };

  const films = await loadLetterboxdWatchlist(addon);

  assert.deepEqual(
    films?.map((m) => m.id),
    ["tt1"],
  );
  assert.deepEqual(asked, [`${BASE}/catalog/movie/my-watchlist.json`]);
});

test("an address without a watchlist says so, and a failed read is an error", async () => {
  standIn({});
  const transportUrl = "https://stand-in.invalid/none/manifest.json";
  assert.equal(
    await loadLetterboxdWatchlist({ manifest: manifest(["popular"]), transportUrl }),
    null,
  );
  await assert.rejects(
    loadLetterboxdWatchlist({ manifest: manifest(["letterboxd-watchlist"]), transportUrl }),
  );
});
