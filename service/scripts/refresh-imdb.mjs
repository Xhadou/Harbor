// Downloads IMDb's published rating files, splits them into fixed-size pieces and uploads them to the service.
//   BASE=https://... ADMIN_KEY=... node scripts/refresh-imdb.mjs [title.ratings.tsv.gz title.episode.tsv.gz]
// Without file arguments the files are downloaded from datasets.imdbws.com.
import { createReadStream, createWriteStream } from "node:fs";
import { mkdtemp } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { createInterface } from "node:readline";
import { Readable } from "node:stream";
import { pipeline } from "node:stream/promises";
import { createGunzip } from "node:zlib";

const BASE = process.env.BASE;
const KEY = process.env.ADMIN_KEY;
if (!BASE || !KEY) throw new Error("BASE and ADMIN_KEY are required");
const RATING_SHARDS = 4096;
const EPISODE_SHARDS = 2048;
const PER_REQUEST = 40;

async function dataset(name, given) {
  if (given) return given;
  const file = join(await mkdtemp(join(tmpdir(), "imdb-")), name);
  const res = await fetch(`https://datasets.imdbws.com/${name}`);
  if (!res.ok || !res.body) throw new Error(`${name}: ${res.status}`);
  await pipeline(Readable.fromWeb(res.body), createWriteStream(file));
  return file;
}

async function* rows(file) {
  let first = true;
  const lines = createInterface({ input: createReadStream(file).pipe(createGunzip()) });
  for await (const line of lines) {
    if (first) {
      first = false;
      continue;
    }
    yield line.split("\t");
  }
}
const num = (tt) => Number(tt.slice(2));

const [ratingsFile, episodesFile] = await Promise.all([
  dataset("title.ratings.tsv.gz", process.argv[2]),
  dataset("title.episode.tsv.gz", process.argv[3]),
]);

const rating = new Map();
const pieces = new Map();
const piece = (key) => pieces.get(key) ?? pieces.set(key, {}).get(key);
for await (const [tt, avg] of rows(ratingsFile)) {
  const n = num(tt);
  const v = Number(avg);
  if (!Number.isFinite(n) || !(v > 0)) continue;
  rating.set(n, v);
  piece(`r/${n % RATING_SHARDS}`)[n] = v;
}
let episodes = 0;
for await (const [ep, parent, season, episode] of rows(episodesFile)) {
  if (season === "\\N" || episode === "\\N") continue;
  const v = rating.get(num(ep));
  if (v === undefined) continue;
  const p = num(parent);
  const own = piece(`e/${p % EPISODE_SHARDS}`);
  (own[p] ??= {})[`${season}:${episode}`] = v;
  episodes += 1;
}
// A refresh that found next to nothing must not replace good data.
if (rating.size < 1_000_000 || episodes < 500_000) {
  throw new Error(`too little data: ${rating.size} titles, ${episodes} episodes`);
}

async function send(shards) {
  for (let attempt = 1; ; attempt += 1) {
    const res = await fetch(`${BASE}/admin/imdb`, {
      method: "PUT",
      headers: { Authorization: `Bearer ${KEY}`, "Content-Type": "application/json" },
      body: JSON.stringify({ shards }),
    });
    if (res.ok) return;
    if (attempt === 4) throw new Error(`upload failed: ${res.status} ${await res.text()}`);
    await new Promise((r) => setTimeout(r, 2000 * attempt));
  }
}

const keys = [...pieces.keys()];
for (let i = 0; i < keys.length; i += PER_REQUEST) {
  await send(
    Object.fromEntries(keys.slice(i, i + PER_REQUEST).map((k) => [k, JSON.stringify(pieces.get(k))])),
  );
}
const stamp = new Date().toISOString();
await send({ updated: stamp });
console.log(`uploaded ${keys.length} pieces: ${rating.size} titles, ${episodes} episode ratings, ${stamp}`);
