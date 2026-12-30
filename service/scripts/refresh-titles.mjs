// Builds the lists of films and shows (src/titles.ts) from TMDB and uploads them to the service.
//   BASE=https://... ADMIN_KEY=... TMDB_KEY=... node scripts/refresh-titles.mjs     (node 22.18+)
import { LISTS, PAGE, card, listKey } from "../src/title-shape.ts";

const BASE = process.env.BASE;
const KEY = process.env.ADMIN_KEY;
const TMDB_KEY = process.env.TMDB_KEY;
if (!BASE || !KEY || !TMDB_KEY) throw new Error("BASE, ADMIN_KEY and TMDB_KEY are required");
const TMDB = process.env.TMDB_BASE ?? "https://api.themoviedb.org/3";
/** Pages of each list, and the most TMDB is asked at once. */
const PAGES = Number(process.env.PAGES ?? 4);
const AT_ONCE = 20;
/** Enough votes to be more than a name. */
const VOTES = { movie: 100, series: 30 };
/** More for the list of every show, which daily dramas known in one country would lead. */
const VOTES_ON_TOP = 100;
/** Talk shows, news, soaps and reality lead TMDB's popularity among shows, and drown the rest. */
const NOT_ON_TOP = [10763, 10764, 10766, 10767];
/** Pages of the week's shows that lead that list. By popularity alone it opens with old long-runners. */
const WEEK_PAGES = 10;
const today = new Date().toISOString().slice(0, 10);

let running = 0;
const waiting = [];
async function ask(path, params = {}) {
  if (running >= AT_ONCE) await new Promise((go) => waiting.push(go));
  running += 1;
  try {
    for (let attempt = 1; ; attempt += 1) {
      const q = new URLSearchParams({ ...params, api_key: TMDB_KEY });
      const res = await fetch(`${TMDB}${path}?${q}`, { signal: AbortSignal.timeout(20_000) }).catch(
        () => null,
      );
      if (res?.ok) return await res.json();
      if (res?.status === 404) return null;
      // The path alone: the whole address has the key in it.
      if (attempt === 5) throw new Error(`TMDB ${path}: ${res?.status ?? "no answer"}`);
      const wait = Number(res?.headers.get("retry-after")) || 1.5 * attempt;
      await new Promise((r) => setTimeout(r, wait * 1000));
    }
  } finally {
    running -= 1;
    waiting.shift()?.();
  }
}

const keywords = new Map();
const keyword = (name) => {
  if (!keywords.has(name))
    keywords.set(
      name,
      ask("/search/keyword", { query: name }).then(
        (r) => (r?.results ?? []).find((k) => k.name.toLowerCase() === name)?.id ?? null,
      ),
    );
  return keywords.get(name);
};

/** TMDB's numbers of a list's titles, most popular first. */
async function numbers(kind, rule) {
  const film = kind === "movie";
  const by = {};
  if (rule?.genre) by.with_genres = String(rule.genre);
  if (rule?.keyword) {
    const id = await keyword(rule.keyword);
    if (!id) return [];
    by.with_keywords = String(id);
  }
  if (!rule && !film) by.without_genres = NOT_ON_TOP.join(",");
  const params = {
    ...by,
    include_adult: "false",
    sort_by: "popularity.desc",
    "vote_count.gte": String(rule ? VOTES[kind] : VOTES_ON_TOP),
    [film ? "primary_release_date.lte" : "first_air_date.lte"]: today,
  };
  const week = rule || film ? [] : await weeksShows();
  const found = await Promise.all(
    Array.from({ length: (PAGES * PAGE) / 20 }, (_, i) =>
      ask(film ? "/discover/movie" : "/discover/tv", { ...params, page: String(i + 1) }),
    ),
  );
  const ids = found.flatMap((p) => p?.results ?? []).map((t) => t.id);
  return [...new Set([...week, ...ids])].slice(0, PAGES * PAGE);
}

/** TMDB's numbers of the shows people look at this week, by the same rules as the list they lead. */
async function weeksShows() {
  const found = await Promise.all(
    Array.from({ length: WEEK_PAGES }, (_, i) => ask("/trending/tv/week", { page: String(i + 1) })),
  );
  return found
    .flatMap((p) => p?.results ?? [])
    .filter(
      (t) =>
        t.vote_count >= VOTES_ON_TOP &&
        t.first_air_date &&
        t.first_air_date <= today &&
        !(t.genre_ids ?? []).some((g) => NOT_ON_TOP.includes(g)),
    )
    .map((t) => t.id);
}

const known = new Map();
function title(kind, id) {
  const key = `${kind}/${id}`;
  if (!known.has(key))
    known.set(
      key,
      ask(`/${kind === "movie" ? "movie" : "tv"}/${id}`, {
        append_to_response: "external_ids,credits,images",
        include_image_language: "en,null",
      }).then((d) => (d && !d.adult && d.poster_path ? card(kind, d) : null)),
    );
  return known.get(key);
}

async function send(lists) {
  for (let attempt = 1; ; attempt += 1) {
    const res = await fetch(`${BASE}/admin/titles`, {
      method: "PUT",
      headers: { Authorization: `Bearer ${KEY}`, "Content-Type": "application/json" },
      body: JSON.stringify({ lists }),
    });
    if (res.ok) return;
    if (attempt === 4) throw new Error(`upload failed: ${res.status} ${await res.text()}`);
    await new Promise((r) => setTimeout(r, 2000 * attempt));
  }
}

const plans = Object.entries(LISTS).flatMap(([kind, genres]) => [
  { kind, genre: null, rule: null },
  ...Object.entries(genres).map(([genre, rule]) => ({ kind, genre, rule })),
]);
await Promise.all(
  plans.map(async (p) => {
    const ids = await numbers(p.kind, p.rule);
    p.titles = (await Promise.all(ids.map((id) => title(p.kind, id)))).filter(Boolean);
  }),
);
// TMDB has no horror among shows: a title is also of the genre whose list it is on. The apps keep
// children away from some genres by these names.
for (const p of plans)
  if (p.rule?.keyword)
    for (const t of p.titles) if (!t.genres.includes(p.genre)) t.genres.push(p.genre);

// A run that found next to nothing must not replace good lists.
const least = Number(process.env.LEAST ?? 100);
const thin = plans.filter((p) => !p.genre && p.titles.length < least);
if (thin.length) throw new Error(`too little data: ${thin.map((p) => p.kind).join(", ")}`);

const pages = plans.flatMap((p) =>
  p.titles.length === 0
    ? []
    : Array.from({ length: PAGES }, (_, i) => [
        listKey(p.kind, p.genre, i),
        // A page that is gone is sent empty, which takes it away.
        p.titles.length > i * PAGE ? JSON.stringify(p.titles.slice(i * PAGE, (i + 1) * PAGE)) : "",
      ]),
);
for (let i = 0; i < pages.length; i += 8) await send(Object.fromEntries(pages.slice(i, i + 8)));
const empty = plans.filter((p) => !p.titles.length).map((p) => `${p.kind} ${p.genre}`);
console.log(
  `uploaded ${plans.length - empty.length} lists with ${known.size} titles${empty.length ? `; nothing for ${empty.join(", ")}` : ""}`,
);
