// Writes what the native Mac app needs to know about the bundled lists and awards,
// macos/Harbor/Lists/lists.json, from the code of the current app. The lists themselves are the
// current app's own files; macos/scripts/build-app.sh copies them.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-lists.mjs [--check]
//
// --check writes nothing, and fails when the file is out of date. Run native-strings.mjs after it:
// "words" are looked up there.
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const load = (file) => import(pathToFileURL(path.join(root, file)).href);
const read = (file) => readFileSync(path.join(root, file), "utf8");

/** A constant that its file keeps to itself. */
const constant = (file, name) => {
  const m = read(file).match(new RegExp(`const ${name}\\b[^=]*= ([\\s\\S]*?\\n[\\]}]);`));
  if (!m) throw new Error(`${name} is gone from ${file}`);
  return new Function(`return ${m[1]}`)();
};
/** What a `switch` answers for each case. */
const answers = (file, name) => {
  const body = read(file).match(new RegExp(`function ${name}\\([\\s\\S]*?\\n}`))?.[0];
  if (!body) throw new Error(`${name} is gone from ${file}`);
  return Object.fromEntries(
    [...body.matchAll(/case "(\w+)":\s*return "([^"]*)"/g)].map((m) => [m[1], m[2]]),
  );
};

const { LIST_SEEDS } = await load("src/lib/curated/catalog.ts");
const { AWARD_CATALOG } = await load("src/lib/awards-catalog.ts");
const SOURCES = { trakt: "Trakt", wikidata: "Wikidata" };

const logoFile = read("src/components/curated-list-logos.ts");
const assets = Object.fromEntries(
  [...logoFile.matchAll(/import (\w+) from "@\/assets\/curated\/([^"]+)"/g)].map((m) => [
    m[1],
    m[2],
  ]),
);
const logos = Object.fromEntries(
  [...logoFile.matchAll(/"([\w-]+)": (\w+),/g)].map((m) => [m[1], assets[m[2]]]),
);

const lists = LIST_SEEDS.map(({ source, expectedCount: _e, rowCount: _r, ...seed }) => ({
  ...seed,
  source:
    SOURCES[source.kind] && source.url
      ? { name: SOURCES[source.kind], url: source.url }
      : undefined,
  logo: logos[seed.id],
}));

const tiles = constant("src/components/award-tiles.tsx", "AWARDS");
const filmKeys = constant("src/lib/awards/award-page.ts", "PRIMARY_FILM_KEYS");
const icons = constant("src/components/icons/award-logo.tsx", "BUNDLED_AWARD_ICONS");
const tints = answers("src/components/icons/award-logo.tsx", "laurelColorFor");
const labels = answers("src/views/person/award-laurel-strip.tsx", "labelFor");
const awards = tiles.map(({ type, name, sub }) => {
  const { title, shorthand, founded, categories } = AWARD_CATALOG[type];
  return {
    type,
    name,
    sub,
    title,
    shorthand,
    founded,
    categories,
    label: labels[type] ?? name,
    filmKeys: filmKeys[type] ?? [],
    tint: tints[type] ?? "#D4AF37",
    logo: path.basename(icons[type] ?? "/awards/trophy.png"),
  };
});

// The five ceremonies for anime, each with a file of its own (anime-awards.ts, anime-award.tsx).
const ANIME_FILES = {
  crunchyroll: "crunchyroll-awards.json",
  taaf: "taaf-awards.json",
  jmaf: "japan-media-arts-awards.json",
  r_anime: "r-anime-awards.json",
  animation_kobe: "animation-kobe-awards.json",
};
const { allAwardSources, awardSourceMeta, readAnimeAwardSource } = await load(
  "src/lib/anime-awards.ts",
);
const animeTints = constant("src/views/anime-award.tsx", "SOURCE_TINTS");
const animeAwards = allAwardSources()
  .map(awardSourceMeta)
  .sort((a, b) => b.prestige - a.prestige)
  .map(({ id, name, shortName, icon }) => {
    const { categories, years } = readAnimeAwardSource(id);
    return {
      type: id,
      name,
      sub: "",
      title: name,
      shorthand: shortName,
      founded: Math.min(...years),
      categories: categories.map((c) => ({ key: c.key, name: c.name })),
      label: shortName,
      filmKeys: categories.map((c) => c.key),
      tint: animeTints[id],
      logo: path.basename(icon),
      file: ANIME_FILES[id],
    };
  });

const roles = new Set();
for (const e of Object.values(JSON.parse(read("src/data/film-registry/entries.json")).entries))
  for (const [role] of e.crew ?? []) roles.add(role);
const words = [
  ...new Set([
    ...lists.flatMap((l) => [l.title, l.curator, l.blurb]),
    ...awards.flatMap((a) => [a.name, a.sub]),
    ...lists.flatMap((l) => (l.companion ? [l.companion.title] : [])),
    ...roles,
  ]),
].sort();

const file = path.join(root, "macos/Harbor/Lists/lists.json");
const text = `${JSON.stringify({ lists, awards, animeAwards, words }, null, 1)}\n`;
const same = existsSync(file) && readFileSync(file, "utf8") === text;
if (process.argv.includes("--check")) {
  if (!same) {
    console.error("macos/Harbor/Lists/lists.json is out of date: run scripts/native-lists.mjs");
    process.exit(1);
  }
} else if (!same) {
  mkdirSync(path.dirname(file), { recursive: true });
  writeFileSync(file, text);
}
console.log(`${lists.length} lists, ${awards.length} awards, ${words.length} words`);
