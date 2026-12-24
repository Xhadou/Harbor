// Writes what the native Mac app needs to know about sports, macos/Harbor/Lists/sports.json, from
// the tables of the current app: leagues, TV networks, racing venues, services, esports titles.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-sports.mjs [--check]
//
// --check writes nothing, and fails when the file is out of date. Run native-strings.mjs after it:
// "words" are looked up there.
import { existsSync, readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const lib = path.join(root, "src/lib/sports");
const load = (file) => import(pathToFileURL(path.join(lib, file)).href);

/** A constant that its file keeps to itself; `given` are the names it uses. */
const constant = (file, name, given = {}) => {
  const m = readFileSync(path.resolve(lib, file), "utf8").match(
    new RegExp(`const ${name}\\b[^=]*= ([\\s\\S]*?\\n[\\]}]\\)?);`),
  );
  if (!m) throw new Error(`${name} is gone from ${file}`);
  return new Function(...Object.keys(given), `return ${m[1]}`)(...Object.values(given));
};
const pattern = (re) => [re.source, re.flags];

const hub = await load("hub-data.ts");
const { LEAGUES } = await load("espn-leagues.ts");
const { REGIONAL_SOCCER_ALIASES } = await load("regional-sports-catalog.ts");
const { HOT_EVENT_LEAGUES } = await load("hot-events.ts");
const { SPORTSDB_LEAGUES } = await load("providers/sportsdb.ts");
const { API_SPORTS_LEAGUES } = await load("providers/api-sports.ts");
const { WATCH_PROVIDERS } = await load("watch-providers.ts");
const { RACING_VENUES } = await load("racing-venues.ts");
const { ESPORTS_GAMES } = await load("esports-catalog.ts");
const { ESPORTS_MAPS } = await load("esports-map-data.ts");
const { leagueLogoSource, LEAGUE_KEY_LOGO_BACKGROUNDS } = await load("league-logo-source.ts");
const branding = await load("league-branding.ts");
const tv = await load("iptv-networks.ts");

// Marks the current app keeps as files of its own are asked from where they were published.
const published = Object.fromEntries(
  Object.entries(branding.LEAGUE_BRANDING).map(([key, src]) => [
    key,
    src.startsWith("/") ? (branding.LEAGUE_BRANDING_SOURCES[key]?.image ?? "") : src,
  ]),
);
// Outlines by Tomislav Bacinger (MIT), under the names the results use.
const tracks = JSON.parse(readFileSync(path.join(root, "src/assets/sports/circuits.json"), "utf8"));
const circuits = Object.fromEntries(
  Object.entries(constant("../../views/sports/f1-track.tsx", "IDS")).flatMap(([name, id]) => {
    const t = tracks.find((c) => c.id === id);
    return t ? [[name, { length: t.length, path: t.path }]] : [];
  }),
);
const league = (l) => {
  const src = leagueLogoSource(l);
  const from = Object.keys(branding.LEAGUE_BRANDING).find(
    (k) => branding.LEAGUE_BRANDING[k] === src,
  );
  return {
    ...l,
    logo: src.startsWith("/") ? (published[l.key] ?? published[from] ?? "") : src,
    canvas: LEAGUE_KEY_LOGO_BACKGROUNDS[l.key] ?? branding.LEAGUE_LOGO_BACKGROUNDS[src],
    site: branding.LEAGUE_BRANDING_SOURCES[l.key]?.page,
  };
};

const leagues = hub.HUB_LEAGUES.map(league);
const groups = hub.HUB_GROUPS.map(({ icon: _icon, ...g }) => g);
const data = {
  leagues,
  /** The first of them ESPN answers for; a tag is looked up among these. */
  espn: LEAGUES.length,
  groups,
  defaults: hub.HUB_DEFAULTS,
  hotLeagues: HOT_EVENT_LEAGUES,
  sportsDb: SPORTSDB_LEAGUES.map(league),
  apiSports: API_SPORTS_LEAGUES.map(league),
  soccerNames: constant("hub-data.ts", "SOCCER_ALIASES", { REGIONAL_SOCCER_ALIASES }),
  clubNames: constant("saudi-team-aliases.ts", "CLUBS"),
  networks: tv.NETWORKS.map((n) => ({ ...n, re: pattern(n.re) })),
  channels: {
    leagueNames: tv.LEAGUE_ALIASES,
    pathRegion: tv.PATH_REGION,
    bloc: tv.BLOC,
    neutralPrefix: [...tv.NEUTRAL_PREFIX],
    commonTeamWords: [...tv.COMMON_TEAM_WORDS],
    teamStop: [...tv.TEAM_STOP],
    patterns: Object.fromEntries(
      Object.entries(tv)
        .filter(([, v]) => v instanceof RegExp)
        .map(([k, v]) => [k, pattern(v)]),
    ),
  },
  watchProviders: WATCH_PROVIDERS,
  racingVenues: RACING_VENUES,
  circuits,
  esports: ESPORTS_GAMES,
  /** The drawings a title's publisher, OpenDota or the game's own files show, floor by floor where there are several. */
  esportsMaps: Object.fromEntries(
    Object.entries({ dota2: "dota", lol: "lol", valorant: "valorant", cs2: "cs2" }).map(([title, kind]) => [
      title,
      ESPORTS_MAPS[kind].map(({ id, name, image, fallbackImage, source, layers }) => ({
        id,
        name,
        image,
        fallbackImage,
        source,
        layers,
      })),
    ]),
  ),
  words: [
    ...new Set([
      ...leagues.map((l) => l.labelEn),
      ...groups.map((g) => g.labelEn),
      ...ESPORTS_GAMES.map((g) => g.genre),
      "American football",
      "Australian rules football",
    ]),
  ].sort(),
};

const file = path.join(root, "macos/Harbor/Lists/sports.json");
const text = `${JSON.stringify(data, null, 1)}\n`;
const same = existsSync(file) && readFileSync(file, "utf8") === text;
if (process.argv.includes("--check")) {
  if (!same) {
    console.error("macos/Harbor/Lists/sports.json is out of date: run scripts/native-sports.mjs");
    process.exit(1);
  }
} else if (!same) writeFileSync(file, text);
console.log(
  `${leagues.length} leagues, ${data.networks.length} networks, ${data.racingVenues.length} venues`,
);
