// What the Table's rules (src/views/play-picker/modern/modern-rules.ts) make of the sources in
// streams-parse.json and of the sources its own tests are written with, as golden JSON for the Swift port.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-picker-goldens.mjs
//
// The Swift tests only read the file; never edit it to make a test pass. Regenerate it here.

import { readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const fixtures = path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures");
const src = (p) => import(pathToFileURL(path.join(root, "src", p)).href);
const rules = await src("views/play-picker/modern/modern-rules.ts");
const { parseStream } = await src("lib/streams/parser/parser-stream.ts");
const { streamDubSub } = await src("components/dub-sub-pill.tsx");
const { addonInstanceKey, anyStreamCached, buildAddonOptions, groupRejections } = await src(
  "views/play-picker/picker-utils.ts",
);

const parsed = JSON.parse(readFileSync(path.join(fixtures, "streams-parse.json"), "utf8"));
const known = parsed.streams.map(({ a, ...s }) =>
  a === undefined ? s : { ...s, addonId: parsed.addons[a][0], addonName: parsed.addons[a][1] },
);

// Every `read({ … })` of the rules' tests that needs nothing from around it.
const tests = readFileSync(path.join(root, "tests/modern-picker-rules.test.ts"), "utf8");
const written = [];
for (const m of tests.matchAll(/\bread\(\{/g)) {
  let depth = 0;
  let at = m.index + 5;
  do {
    if (tests[at] === "{") depth += 1;
    if (tests[at] === "}") depth -= 1;
    at += 1;
  } while (depth > 0 && at < tests.length);
  try {
    written.push({
      addonId: "addon",
      addonName: "Addon",
      ...new Function(`return (${tests.slice(m.index + 5, at)})`)(),
    });
  } catch {
    // Written with a variable of its test.
  }
}
for (const m of tests.matchAll(/^\s+"((?:[^"\\]|\\.){12,})",?$/gm)) {
  const text = JSON.parse(`"${m[1]}"`);
  written.push({ addonId: "addon", addonName: "Addon", title: text, infoHash: "a".repeat(40) });
  written.push({
    addonId: "addon",
    addonName: "Addon",
    name: "Addon 1080p",
    description: text,
    url: "https://example.com/x",
  });
}
written.push({
  addonId: "hub",
  addonName: "Hub",
  name: "Watch",
  title: "Some.Film.2024.1080p.WEB-DL.x264-GRP.mkv ⚡",
  externalUrl: "https://example.com/watch",
});

const scored = (s) => ({ ...parseStream(s), score: 0, reasons: [], tier: "SD" });
const all = [...known.filter((_, i) => i % 2 === 0), ...written].map(scored);
const facts = all.map((s) => ({
  title: rules.sourceTitle(s),
  line: rules.sourceLine(s),
  words: rules.sourceWords(s),
  first: rules.sourceWords(s, false),
  resolution: rules.knownResolution(s),
  seeders: rules.knownSeeders(s),
  size: rules.knownSize(s),
  atmos: rules.hasAtmos(s),
  ready: rules.startsAtOnce(s),
}));

const orders = [];
const groups = [];
const keys = ["name", "resolution", "seeders", "size"];
for (let from = 0; from < all.length; from += 90) {
  const isEpisode = (from / 90) % 2 === 0;
  const isAnime = (from / 90) % 3 === 0;
  const list = all
    .slice(from, from + 90)
    .map((s, i) => (i % 7 === 0 ? { ...s, addonUrl: "https://example.com/realdebrid=x" } : s));
  const urls = list.map((s) => s.addonUrl ?? null);
  const place = new Map(list.map((s, i) => [s, i]));
  const names = new Map(buildAddonOptions(list).map((o) => [o.id, o.name]));
  const ctx = {
    isEpisode,
    noneCached: false,
    dubSub: (s) => (rules.opensPage(s) ? null : streamDubSub(s.audioLanguages, isAnime)),
    addonOf: (s) => ({
      id: addonInstanceKey(s),
      name: names.get(addonInstanceKey(s)) ?? s.addonName,
    }),
  };
  for (const key of keys) {
    for (const dir of ["asc", "desc"])
      orders.push({
        from,
        key,
        dir,
        order: rules.sortModern(list, { key, dir }).map((s) => place.get(s)),
      });
  }
  const choices = [
    {},
    { resolution: "4K" },
    { resolution: "1080p", hdr: "HDR10" },
    { availability: "Cached", codec: "HEVC" },
    { source: "WEB-DL", audio: "Atmos", resolution: "SD" },
  ];
  for (const filters of choices) {
    groups.push({
      from,
      isEpisode,
      isAnime,
      urls,
      filters,
      shown: rules.applyModernFilters(list, filters, ctx).map((s) => place.get(s)),
      ...rules.modernGroups(list, filters, ctx),
    });
  }
}

// The pick and its reasons, with what a debrid says of every fifth source, and rows held under the pointer.
const picks = [];
const debridSets = [
  [],
  [{ slug: "tb", name: "TorBox", queueCache: true }],
  [
    { slug: "rd", name: "Real-Debrid" },
    { slug: "tb", name: "TorBox", queueCache: true },
  ],
];
for (let from = 0; from < all.length; from += 60) {
  const w = from / 60;
  const list = all.slice(from, from + 60).map((s, i) => ({
    ...s,
    cached: i % 5 === 0 && s.infoHash ? { ...s.cached, tb: true } : s.cached,
    inLibrary: i % 15 === 0 && s.infoHash ? { tb: true } : s.inLibrary,
  }));
  const at = (s) => (s ? list.indexOf(s) : null);
  const failed = new Set(list.filter((_, i) => i % 4 === w % 4));
  const ranked = list.slice().reverse();
  const preferred = w % 2 ? list[(w * 7) % list.length] : null;
  const episode =
    w % 3 === 0
      ? null
      : {
          season: 1 + (w % 2),
          episode: 1 + (w % 12),
          absolute: w % 3 === 1 ? 13 + w : null,
          anySeason: w % 6 === 1,
        };
  const debrids = debridSets[w % 3];
  picks.push({
    from,
    preferred: at(preferred),
    episode,
    debrids: debrids.map((d) => d.slug),
    pick: at(rules.pickModern({ list, preferred, ranked, failed })),
    reasons: list.map((pick, i) =>
      rules.pickReasons({
        pick,
        list,
        episode,
        playedLast: i % 9 === 0,
        debrids,
        addonCached: anyStreamCached(pick),
        canStreamDirectly: w % 2 === 0,
      }),
    ),
  });
}
const held = [
  [
    ["a1", "b1", "c1"],
    ["c1", "a2", "d1"],
  ],
  [
    ["a1", "a2", "b1"],
    ["a3", "a2", "a4", "b1"],
  ],
  [["a1"], []],
  [
    ["a1", "b1"],
    ["a2", "b2"],
  ],
].flatMap(([shown, incoming]) =>
  [true, false].map((holding) => ({
    shown,
    incoming,
    holding,
    ...rules.holdRows(shown, incoming, holding, (r) => r[0]),
  })),
);
const reasons = [
  "suspicious-extension:exe",
  "cinema-window-cam",
  "size-stub",
  "size-too-large-4k",
  "year-mismatch:1999",
  "season-mismatch-2",
  "episode-mismatch",
  "season-pack-no-file-idx",
  "scam-score-9",
  "dead-torrent-zero-seeders",
  "language-mismatch",
  "trailer-or-extra",
  "movie-stub-too-small",
  "title-mismatch",
  "other-thing",
  "size-stub",
  "episode-mismatch",
  "season-mismatch-1",
];
const leftOut = {
  reasons,
  groups: groupRejections(reasons.map((reason) => ({ stream: all[0], reason }))),
};

const out = { streams: all.length, every: 2, written, facts, orders, groups, picks, held, leftOut };
writeFileSync(path.join(fixtures, "picker-table.json"), JSON.stringify(out) + "\n");
console.log(`${all.length} sources, ${written.length} from the tests`);
