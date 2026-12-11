// Turns IMDb's published dataset files into small static files the service serves.
//   node scripts/build-imdb.mjs <title.ratings.tsv> <title.episode.tsv>
// Output goes to imdb-data/ (not committed; run again and redeploy to refresh the numbers).
import { createReadStream, mkdirSync, rmSync, writeFileSync } from "node:fs";
import { createInterface } from "node:readline";

const [ratingsFile, episodesFile] = process.argv.slice(2);
if (!ratingsFile || !episodesFile) throw new Error("usage: build-imdb.mjs <ratings.tsv> <episodes.tsv>");
const OUT = new URL("../imdb-data/", import.meta.url).pathname;
const RATING_SHARDS = 4096;
const EPISODE_SHARDS = 2048;

async function* rows(file) {
  let first = true;
  for await (const line of createInterface({ input: createReadStream(file) })) {
    if (first) { first = false; continue; }
    yield line.split("\t");
  }
}
const num = (tt) => Number(tt.slice(2));

rmSync(OUT, { recursive: true, force: true });
mkdirSync(`${OUT}r`, { recursive: true });
mkdirSync(`${OUT}e`, { recursive: true });

const rating = new Map();
const rShards = Array.from({ length: RATING_SHARDS }, () => ({}));
for await (const [tt, avg] of rows(ratingsFile)) {
  const n = num(tt);
  const v = Number(avg);
  if (!Number.isFinite(n) || !(v > 0)) continue;
  rating.set(n, v);
  rShards[n % RATING_SHARDS][n] = v;
}
rShards.forEach((s, i) => writeFileSync(`${OUT}r/${i}.json`, JSON.stringify(s)));

const eShards = Array.from({ length: EPISODE_SHARDS }, () => ({}));
let kept = 0;
for await (const [ep, parent, season, episode] of rows(episodesFile)) {
  if (season === "\\N" || episode === "\\N") continue;
  const v = rating.get(num(ep));
  if (v === undefined) continue;
  const p = num(parent);
  (eShards[p % EPISODE_SHARDS][p] ??= {})[`${season}:${episode}`] = v;
  kept += 1;
}
eShards.forEach((s, i) => writeFileSync(`${OUT}e/${i}.json`, JSON.stringify(s)));
console.log(`titles ${rating.size}, episode ratings ${kept}`);
