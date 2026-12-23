// What the released app starts by itself, over 240 lists of sources, for AutoChoiceTests.swift.
// node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-auto-choice.mjs
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { pathToFileURL } from "node:url";

// The hook as a plain function: it only memoizes.
const hook = join(mkdtempSync(join(tmpdir(), "harbor-auto-")), "hook.ts");
writeFileSync(
  hook,
  readFileSync("src/views/play-picker/use-auto-candidates.ts", "utf8")
    .replace('import { useMemo } from "react";', "const useMemo = (f: any, _: any) => f();")
    .replace('"./picker-utils"', '"@/views/play-picker/picker-utils"'),
);
const kept = new Map();
globalThis.localStorage ??= {
  getItem: (k) => kept.get(k) ?? null,
  setItem: (k, v) => void kept.set(k, v),
  removeItem: (k) => void kept.delete(k),
};
globalThis.window ??= globalThis;
window.__TAURI_INTERNALS__ = {};
window.addEventListener ??= () => {};
window.dispatchEvent ??= () => true;
localStorage.setItem(
  "harbor.settings",
  JSON.stringify({ torrentsDisabled: false, directTorrentStream: true }),
);
const { parseStream } = await import("@/lib/streams/parser");
const { hasCachedMarker, hasUncachedMarker } = await import("@/lib/streams/cached");
const { markStreamDead } = await import("@/lib/dead-streams");
const { useAutoCandidates } = await import(pathToFileURL(hook).href);
const H = (n) => String(n).repeat(40).slice(0, 40);
const GB = 1073741824;
const a = (addonId, addonName, o) => ({ addonId, addonName, ...o });
const T = (o) => a("com.stremio.torrentio.addon", "Torrentio", o),
  C = (o) => a("stremio.comet.fast", "Comet", o),
  W = (o) => a("org.web", "Webby", o);
const streams = [
  T({
    name: "Torrentio\n4k",
    title: "Severance.S02E03.2160p.WEB-DL.DV.HEVC-FLUX\n👤 90 💾 14.2 GB",
    infoHash: H(1),
    fileIdx: 0,
  }),
  T({
    name: "Torrentio\n1080p",
    title: "Severance.S02E03.1080p.WEB-DL.H264-NTb\n👤 40 💾 3.1 GB",
    infoHash: H(2),
  }),
  T({
    name: "Torrentio\n1080p",
    title: "Severance.S02.COMPLETE.1080p.BluRay.x265-ION10\n👤 12 💾 30 GB",
    infoHash: H(3),
    fileIdx: 2,
  }),
  T({
    name: "[RD+] Torrentio\n1080p",
    title: "Severance.S02E03.1080p.WEB.H264-SuccessfulCrab\n👤 5 💾 2.6 GB",
    url: "https://a.test/r/1",
    behaviorHints: { bingeGroup: "torrentio|1080p|WEB|SC" },
  }),
  T({
    name: "[RD download] Torrentio\n4k",
    title: "Severance.S02E03.2160p.WEB.H265-CREATiVE\n👤 6 💾 9 GB",
    url: "https://a.test/r/2",
    behaviorHints: { bingeGroup: "torrentio|4k|WEB|CR" },
  }),
  C({
    name: "[RD⚡] Comet 1080p",
    description: "Severance.S02E03.1080p.AMZN.WEB-DL.DDP5.1.H264-FLUX\n💾 3.4 GB",
    url: "https://c.test/1",
    behaviorHints: {
      bingeGroup: "comet|flux|1080",
      filename: "Severance.S02E03.1080p.AMZN.WEB-DL.DDP5.1.H264-FLUX.mkv",
    },
  }),
  C({
    name: "[RD⚡] Comet 720p",
    description: "Severance.S02E04.720p.WEB-DL.H264-FLUX\n💾 1.1 GB",
    url: "https://c.test/2",
    behaviorHints: {
      bingeGroup: "comet|flux|720",
      filename: "Severance.S02E04.720p.WEB-DL.H264-FLUX.mkv",
    },
  }),
  C({
    name: "[RD⬇️] Comet 4K",
    description: "Severance.S02E03.2160p.WEB-DL.H265-FLUX",
    url: "https://c.test/3",
    behaviorHints: {
      bingeGroup: "comet|flux|4k",
      filename: "Severance.S02E03.2160p.WEB-DL.H265-FLUX.mkv",
    },
  }),
  W({ name: "Webby", title: "Severance 2x03 GERMAN 1080p WEB h264-WvF", url: "https://w.test/1" }),
  W({ name: "Webby", title: "Severance S02E03 MULTi FRENCH 720p HDTV", url: "https://w.test/2" }),
  W({ name: "Webby 480p", title: "Another Show S02E03 480p", url: "https://w.test/3" }),
  W({
    name: "Webby (queue)",
    title: "Severance.S02E02-E03.1080p.WEB.x264-NTb",
    url: "https://w.test/4",
  }),
  W({ name: "Webby", title: "watch now", externalUrl: "https://w.test/page" }),
  a("org.watchhub", "WatchHub", {
    name: "WatchHub",
    title: "Apple TV+",
    url: "https://hub.test/1",
  }),
  a("me.tb", "TorBox", {
    name: "TorBox (Your Media) 1080p",
    title: "Severance.S02E03.1080p (Your Media)",
    url: "https://t.test/1",
  }),
  a("me.tb", "TorBox", {
    name: "TorBox instant",
    title: "Severance.S02E03.1080p.WEB-DL.x265-MeGusta Instant",
    infoHash: H(4),
  }),
  W({
    name: "Webby",
    title: "Severance.S02E03.1080p.WEB.H264.JAPANESE-NTb",
    url: "https://w.test/5",
  }),
  T({
    name: "Torrentio\n720p",
    title: "Severance.S02E03.720p.WEB.H264-FLUX\n👤 1 💾 1 GB",
    infoHash: H(5),
  }),
  W({
    name: "Webby",
    title: "Severance.Season.2.1080p.WEB-DL.H264-NTb",
    url: "https://w.test/6",
    behaviorHints: { bingeGroup: "webby|pack" },
  }),
  T({ name: "Torrentio\n4k", title: "Severance 2160p REMUX\n👤 22 💾 41 GB", infoHash: H(6) }),
];
const older = [
  C({
    name: "[RD⚡] Comet 1080p",
    description: "Severance.S02E02.1080p.AMZN.WEB-DL.DDP5.1.H264-FLUX",
    url: "https://c.test/old",
    behaviorHints: { bingeGroup: "comet|flux|1080" },
  }),
  T({ name: "Torrentio", title: "Severance.S02E02.1080p.WEB-DL.H264-NTb", infoHash: H(7) }),
  W({ name: "Webby", title: "Severance 2x02 GERMAN 720p WEB h264-WvF", url: "https://w.test/old" }),
  T({
    name: "Torrentio",
    title: "Severance.S02.COMPLETE.1080p.BluRay.x265-ION10",
    infoHash: H(3),
    fileIdx: 1,
  }),
  a("gone.addon", "Gone", {
    name: "Gone",
    title: "Severance.S02E02.720p.WEB.H264-FLUX",
    url: "https://g.test/1",
    behaviorHints: { bingeGroup: "gone" },
  }),
];
const parse = (s, i) => ({
  ...parseStream(s),
  cached: {},
  inLibrary: {},
  ordinal: i,
  score: 0,
  reasons: [],
  tier: "1080p",
});
const entry = (s) => {
  const p = parse(s, 0);
  return {
    infoHash: p.infoHash ?? null,
    fileIdx: p.fileIdx ?? null,
    addonId: p.addonId,
    url: p.url,
    parsedTitle: p.parsedTitle ?? null,
    resolution: p.resolution ?? null,
    releaseGroup: p.releaseGroupNormalized ?? null,
    source: p.source ?? null,
    audioLanguages: p.audioLanguages ?? null,
    size: p.size ?? null,
    bingeGroup: p.behaviorHints?.bingeGroup ?? null,
    savedAt: 1,
  };
};
markStreamDead(streams[9], "test");
let seed = 7;
const rnd = (n) => {
  seed = (seed * 1103515245 + 12345) & 0x7fffffff;
  return (seed >> 8) % n;
};
const addonSets = [
  ["com.stremio.torrentio.addon", "stremio.comet.fast", "org.web", "me.tb"],
  ["org.web", "me.tb", "com.stremio.torrentio.addon"],
  ["me.tb", "stremio.comet.fast"],
];
const names = {
  "com.stremio.torrentio.addon": "Torrentio",
  "stremio.comet.fast": "Comet",
  "org.web": "Webby",
  "me.tb": "TorBox",
};
const hosts = [
  null,
  null,
  null,
  {
    title: "Severance.S02E03.1080p.WEB-DL.H264-NTb",
    resolution: "1080p",
    sizeBytes: 3.1 * GB,
    infoHash: H(2),
  },
  { title: "Severance 720p FLUX", resolution: "720p", infoHash: H(9) },
];
const cases = [];
for (let n = 0; n < 240; n++) {
  const pickd = streams.map((_, i) => i).filter(() => rnd(10) < (n % 6 === 0 ? 2 : 7));
  const cut = rnd(4) === 0 ? pickd.filter(() => rnd(3) > 0) : pickd;
  const c = {
    raw: pickd,
    all: cut,
    addons: addonSets[rnd(3)],
    kid: rnd(5) === 0,
    packs: rnd(4) === 0,
    langs: [[], ["German"], ["English"], ["fr"]][rnd(4)],
    ep: [[2, 3], [2, 3], [2, 4], null, [null, 3]][rnd(5)],
    held: rnd(3) === 0 ? [2, 1][rnd(2)] : null,
    off: rnd(6) === 0,
    played: rnd(3) === 0 ? rnd(streams.length) : null,
    series: rnd(2) === 0 ? rnd(older.length) : null,
    locked: false,
    host: rnd(5),
    anime: rnd(6) === 0,
  };
  c.locked = c.series != null && rnd(3) === 0;
  const all = streams.map((s, i) => {
    const p = parse(s, i);
    if (i === c.held) p.cached = { rd: true };
    return p;
  });
  const isCached = (s) =>
    (s.url != null && !s.infoHash && !hasUncachedMarker(s)) ||
    s.cached.rd === true ||
    hasCachedMarker(s);
  const out = useAutoCandidates({
    filteredPicker: {
      all: cut.map((i) => all[i]),
      allRaw: pickd.map((i) => all[i]),
      primary: null,
    },
    previousPlayback: c.played != null ? entry(streams[c.played]) : null,
    sourceEntry: c.series != null ? entry(older[c.series]) : null,
    sourceEntryLineage: !c.locked,
    sourceEntryBestEffort: !c.locked,
    sourceEntryFirst: c.locked,
    isCached,
    addons: c.addons.map((id) => ({ manifest: { id } })),
    hasStrongAddon: c.addons.some((x) => /mediafusion|comet/i.test(names[x])),
    isTorrentioStream: (s) => /torrentio/i.test(s.addonName),
    preferredLangs: c.langs,
    hostSource: hosts[c.host],
    prefer1080: c.kid,
    preferPacks: c.packs,
    season: c.ep?.[0] ?? null,
    episode: c.ep?.[1] ?? null,
    expectedTitle: "Severance",
    expectedTitles: c.anime ? ["Another Show", "Severance"] : [],
    isAnime: c.anime,
    filterDisabled: c.off,
  });
  c.out = out.map((s) => (s.addonName === "Host" ? -1 : s.ordinal));
  cases.push(c);
}
writeFileSync(
  "macos/Harbor/Tests/HarborKitTests/Fixtures/auto-choice.json",
  JSON.stringify({ streams, older, names, hosts, dead: 9, cases }),
);
console.log(cases.length, "lists");
