// What the List's menus (src/views/play-picker/stream-facets.ts), its addons and its order
// (stremio-layout.tsx) make of the sources in streams-parse.json, as golden JSON for the Swift port.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-list-goldens.mjs
//
// The Swift tests only read the file; never edit it to make a test pass. Regenerate it here.

import { readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const fixtures = path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures");
const src = (p) => import(pathToFileURL(path.join(root, "src", p)).href);
const { FACET_DIMS, facetOptions, matchesFacets } = await src("views/play-picker/stream-facets.ts");
const { buildAddonOptions, needsDownload } = await src("views/play-picker/picker-utils.ts");
const { sortStreams } = await src("lib/streams/source-sort.ts");
const { parseStream } = await src("lib/streams/parser/parser-stream.ts");

const parsed = JSON.parse(readFileSync(path.join(fixtures, "streams-parse.json"), "utf8"));
const all = parsed.streams.map(({ a, ...s }) => {
  const known =
    a === undefined ? s : { ...s, addonId: parsed.addons[a][0], addonName: parsed.addons[a][1] };
  return { ...parseStream(known), score: 0, reasons: [], tier: "SD" };
});

const isInstantText = (s) => {
  const haystack = `${s.name ?? ""} ${s.title ?? ""} ${s.description ?? ""}`.toLowerCase();
  return /\binstant\b/.test(haystack) || haystack.includes("⚡");
};
// As in stremio-layout.tsx, which has it inside its component.
const byAddon = (rank) => (a, b) => {
  const shop = (s) => (/watchhub/i.test(s.addonId) || /watchhub/i.test(s.addonName ?? "") ? 1 : 0);
  if (shop(a) !== shop(b)) return shop(a) - shop(b);
  const fetched = (s) => (needsDownload(s) ? 1 : 0);
  if (fetched(a) !== fetched(b)) return fetched(a) - fetched(b);
  const place = (s) => rank.get(s.addonUrl ?? "") ?? 9999;
  if (place(a) !== place(b)) return place(a) - place(b);
  return (isInstantText(b) ? 1 : 0) - (isInstantText(a) ? 1 : 0);
};

const size = 120;
const choices = [
  {},
  { resolution: "4K" },
  { resolution: "1080p", hdr: "HDR" },
  { cached: "Cached", codec: "HEVC" },
  { source: "WEB-DL", audio: "Atmos", resolution: "SD" },
];
const lists = [];
for (let from = 0; from < all.length; from += size) {
  const list = all.slice(from, from + size).map((s, i) => ({
    ...s,
    addonUrl: `https://addon-${(i * 7) % 5}.example/${i % 2 ? "torbox=x" : "y"}/manifest.json`,
    addonName: i % 5 === 3 ? "WatchHub" : (s.addonName ?? "Addon"),
    cached: i % 4 === 0 && s.infoHash ? { ...s.cached, tb: true } : s.cached,
  }));
  const place = new Map(list.map((s, i) => [s, i]));
  const urls = [...new Set(list.map((s) => s.addonUrl))].reverse();
  const rank = new Map(urls.map((u, i) => [u, i]));
  lists.push({
    from,
    urls: list.map((s) => s.addonUrl),
    names: list.map((s) => s.addonName),
    cached: list.map((_, i) => i % 4 === 0),
    installed: urls,
    addons: buildAddonOptions(list, rank).map((o) => [o.id, o.count]),
    order: list
      .slice()
      .sort(byAddon(rank))
      .map((s) => place.get(s)),
    sizes: sortStreams(list, "size-desc").map((s) => place.get(s)),
    filters: choices.map((facet) => ({
      facet,
      shown: list.filter((s) => matchesFacets(s, facet)).map((s) => place.get(s)),
      menus: FACET_DIMS.map((dim) => {
        const base = list.filter((s) => matchesFacets(s, facet, dim.key));
        return { key: dim.key, options: facetOptions(base, dim), total: base.length };
      }).filter((m) => m.options.length >= 2 || facet[m.key]),
    })),
  });
}

writeFileSync(path.join(fixtures, "picker-list.json"), `${JSON.stringify({ size, lists })}\n`);
console.log(`${lists.length} lists`);
