// Builds the People page's lists from TMDB and uploads them to the service.
//   BASE=https://... ADMIN_KEY=... TMDB_KEY=... node scripts/refresh-rankings.mjs
import { build, DEPARTMENTS } from "./rankings-lib.mjs";

const BASE = process.env.BASE;
const KEY = process.env.ADMIN_KEY;
const TMDB_KEY = process.env.TMDB_KEY;
if (!BASE || !KEY || !TMDB_KEY) throw new Error("BASE, ADMIN_KEY and TMDB_KEY are required");
const TMDB = process.env.TMDB_BASE ?? "https://api.themoviedb.org/3";
const POPULAR_PAGES = 100;
const TRENDING_PAGES = 25;

async function page(path, n) {
  for (let attempt = 1; ; attempt += 1) {
    const res = await fetch(`${TMDB}${path}?api_key=${TMDB_KEY}&page=${n}`);
    if (res.ok) return (await res.json()).results ?? [];
    if (attempt === 4) throw new Error(`TMDB ${path} page ${n}: ${res.status}`);
    await new Promise((r) => setTimeout(r, 1500 * attempt));
  }
}

async function pages(path, count) {
  const out = [];
  for (let n = 1; n <= count; n += 10) {
    const batch = await Promise.all(
      Array.from({ length: Math.min(10, count - n + 1) }, (_, i) => page(path, n + i)),
    );
    out.push(...batch.flat());
  }
  return out;
}

async function previousList(name) {
  const res = await fetch(`${BASE}/rank/${name}.json`, { cache: "no-store" }).catch(() => null);
  return res?.ok ? await res.json().catch(() => null) : null;
}

async function send(lists) {
  for (let attempt = 1; ; attempt += 1) {
    const res = await fetch(`${BASE}/admin/rankings`, {
      method: "PUT",
      headers: { Authorization: `Bearer ${KEY}`, "Content-Type": "application/json" },
      body: JSON.stringify({ lists }),
    });
    if (res.ok) return;
    if (attempt === 4) throw new Error(`upload failed: ${res.status} ${await res.text()}`);
    await new Promise((r) => setTimeout(r, 2000 * attempt));
  }
}

const [popular, trending] = await Promise.all([
  pages("/person/popular", POPULAR_PAGES),
  pages("/trending/person/week", TRENDING_PAGES),
]);
const previous = {};
for (const source of ["trending", "tmdb", "consensus"]) {
  for (const dept of DEPARTMENTS) {
    const name = `${source}-${dept.toLowerCase()}-all`;
    const list = await previousList(name);
    if (list) previous[name] = list;
  }
}
const { lists, manifest } = build({ popular, trending, previous });

// A run that found next to nothing must not replace good lists.
const acting = lists["tmdb-acting-all"]?.length ?? 0;
if (popular.length < 1000 || acting < 50)
  throw new Error(`too little data: ${popular.length} people, ${acting} actors`);

const names = Object.keys(lists);
for (let i = 0; i < names.length; i += 8) {
  await send(Object.fromEntries(names.slice(i, i + 8).map((k) => [k, JSON.stringify(lists[k])])));
}
await send({ manifest: JSON.stringify(manifest) });
console.log(
  `uploaded ${names.length} lists from ${popular.length} popular and ${trending.length} trending people`,
);
