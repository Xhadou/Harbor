// Answers of the current app's debrid library matching, for the native Mac app's tests
// (macos/Harbor/Tests/HarborKitTests/Debrid). From the root:
// node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-debrid-goldens.mjs
import { writeFileSync } from "node:fs";
import { fetchLibraryStreams } from "../src/lib/streams/library.ts";

const f = (...names) => names.map((name, i) => ({ id: String(i), name, size: 1e9 }));
const entries = [
  { id: "1", hash: "a1", name: "Dune.Part.Two.2024.1080p.BluRay.x264-GRP" },
  { id: "2", hash: "a2", name: "Dune.1984.1080p.BluRay.x264-GRP" },
  {
    id: "3",
    hash: "a3",
    name: "Severance.S01.1080p.WEB-DL",
    files: f("Severance.S01E01.mkv", "Severance.S01E02.mkv", "notes.txt"),
  },
  { id: "4", hash: "a4", name: "Severance.S02E02.2160p.WEB-DL.mkv" },
  {
    id: "5",
    hash: "a5",
    name: "Frieren Batch",
    files: f(
      "Frieren NCOP.mkv",
      "10 Frieren.mkv",
      "2 Frieren.mkv",
      "1 Frieren.mkv",
      "3 Frieren.mkv",
    ),
  },
  { id: "6", hash: "", name: "Dune.Part.Two.2024.720p" },
  {
    id: "7",
    hash: "a7",
    name: "Severance Complete",
    files: f("Severance - a.mkv", "Severance - b.mkv", "Severance - c.mkv"),
  },
  {
    id: "8",
    hash: "a8",
    name: "[Sub] Frieren - 03 [1080p].mkv",
    files: f("[Sub] Frieren - 03 [1080p].mkv"),
  },
  { id: "9", hash: "a9", name: "Amélie.2001.FRENCH.1080p" },
];
const queries = [
  { type: "movie", imdbId: "", title: "Dune: Part Two", year: 2024 },
  { type: "movie", imdbId: "", title: "Dune", year: 1984 },
  { type: "movie", imdbId: "", title: "Amélie", year: 2001 },
  { type: "movie", imdbId: "", title: "Dune" },
  { type: "series", imdbId: "", title: "Severance", season: 1, episode: 2 },
  { type: "series", imdbId: "", title: "Severance", season: 2, episode: 2 },
  { type: "series", imdbId: "", title: "Severance", season: 1, episode: 3 },
  { type: "series", imdbId: "", title: "Frieren", episode: 3 },
  { type: "series", imdbId: "", title: "Frieren", season: 1, episode: 2 },
];
const out = [];
for (const q of queries) {
  const s = await fetchLibraryStreams(
    [{ slug: "rd", listLibrary: async () => ({ ok: true, data: entries }) }],
    q,
    new AbortController().signal,
  );
  out.push({
    query: q,
    streams: s.map((x) => ({
      name: x.name,
      title: x.title,
      infoHash: x.infoHash,
      fileIdx: x.fileIdx ?? null,
      addonId: x.addonId,
      addonName: x.addonName,
    })),
  });
}
writeFileSync(
  "macos/Harbor/Tests/HarborKitTests/Fixtures/debrid-library.json",
  JSON.stringify({ entries, cases: out }, null, 1) + "\n",
);
