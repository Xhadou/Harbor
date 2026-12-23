// What the addon store (src/lib/addons-store/{store,recommend,reorder}.ts) says of made-up addons,
// as golden JSON for the Swift port.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-addon-goldens.mjs
//
// The Swift tests only read the file; never edit it to make a test pass. Regenerate it here.

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const out = path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/addon-store.json");
const src = (p) => import(pathToFileURL(path.join(root, "src", p)).href);
const { categorizeAddon, isAdultAddon } = await src("lib/addons-store/store.ts");
const { recommendedAddons, relatedAddons } = await src("lib/addons-store/recommend.ts");
const { applyOrderToItems, moveItem, validateReorder } = await src("lib/addons-store/reorder.ts");

const names = [
  "Torrentio",
  "Torrentio RD",
  "Torrentio [TB] | ElfHosted",
  "Comet",
  "Comet by someone",
  "MediaFusion | Community",
  "Anime Kitsu",
  "Kitsu Catalogues",
  "MyAnimeList lists",
  "Live TV Italy",
  "Pluto.tv",
  "M3U Player",
  "F1 Replays",
  "Football Highlights",
  "NBA nights",
  "OpenSubtitles v4",
  "Subs Free",
  "Cyberflix Catalog",
  "TMDB Addon",
  "Trakt lists",
  "Ratings",
  "Hentai Stream",
  "Adult Swim",
  "XXX films",
  "Premiumize",
  "Debrid Search",
  "Film-Club",
  "Émile's films",
  "Local Files",
  "Calendar",
];
const resources = [
  ["stream"],
  ["catalog", "meta"],
  ["subtitles"],
  [{ name: "stream", types: ["movie"] }, "catalog"],
  ["meta"],
  [],
];
const types = [["movie"], ["movie", "series"], ["series", "anime"], ["tv"], ["channel"], ["other"]];
const prefixes = [["tt"], ["kitsu:"], undefined, ["mal:"], ["tmdb:"]];
const says = [
  "Streams from many providers.",
  "A list of films.",
  "Sports of every kind, live.",
  "Anime from Jikan.",
  "Watch the broadcast.",
  "",
];
const addons = names.map((name, i) => ({
  transportUrl: `https://a${i % 11}.example.org/${i}/manifest.json`,
  manifest: {
    id: `org.example.${i}`,
    version: "1.0.0",
    name,
    description: says[(i * 5) % says.length],
    types: types[(i * 7) % types.length],
    resources: resources[(i * 3 + (i >> 2)) % resources.length],
    idPrefixes: prefixes[(i * 2) % prefixes.length],
    ...(i % 13 === 5 ? { behaviorHints: { adult: true } } : {}),
  },
}));
const extra = (id, name, more) =>
  addons.push({
    transportUrl: `https://x.example.org/${id}/manifest.json`,
    manifest: { id: `org.extra.${id}`, version: "1.0.0", name, types: ["movie"], ...more },
  });
extra("subs", "Captions", { resources: ["subtitles", "stream"] });
extra("subs2", "Captions two", { resources: [{ name: "subtitles", types: ["movie"] }] });
extra("none", "Helper", { resources: [] });
extra("bare", "Bare", {});
extra("malice", "Malice", { resources: ["catalog"], idPrefixes: ["malice:"] });
const resolved = addons.map((a) => ({
  manifest: a.manifest,
  transportUrl: a.transportUrl,
  source: "community",
  installed: false,
}));
const ids = (list) => list.map((r) => r.manifest.id);
const installed = new Set(["org.example.0", "org.example.6", "org.example.16"]);

const urls = addons.slice(0, 6).map((a) => a.transportUrl);
const small = addons.slice(0, 6);
const orders = [
  [...urls].reverse(),
  [urls[3], urls[3], urls[0]],
  ["https://gone.example/manifest.json", urls[5]],
  [],
];
const lists = {
  same: [...small].reverse(),
  short: small.slice(1),
  twice: [...small.slice(1), small[1]],
  other: small.map((a, i) => (i ? a : { ...a, manifest: { ...a.manifest, version: "2" } })),
};

const golden = {
  addons,
  kinds: resolved.map(categorizeAddon),
  adult: resolved.map(isAdultAddon),
  related: resolved.map((r) => ids(relatedAddons(r, resolved))),
  recommended: resolved.map((r) =>
    ids(recommendedAddons(r, resolved, installed, new Set(["org.example.3"]))),
  ),
  installed: [...installed],
  orders: orders.map((o) => ({
    order: o,
    gives: applyOrderToItems(small, o).map((a) => a.transportUrl),
  })),
  moves: [
    [0, 3],
    [5, 0],
    [2, 99],
    [4, -3],
    [9, 1],
    [1, 1],
  ].map(([from, to]) => ({ from, to, gives: moveItem([0, 1, 2, 3, 4, 5], from, to) })),
  valid: Object.fromEntries(
    Object.entries(lists).map(([k, l]) => [k, validateReorder(small, l).ok]),
  ),
};
writeFileSync(out, `${JSON.stringify(golden, null, 1)}\n`);
console.log(`${addons.length} addons, kinds ${[...new Set(golden.kinds)].join(" ")}`);
