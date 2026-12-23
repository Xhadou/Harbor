// Runs the TypeScript's Sports rules (src/lib/sports) over scoreboards, calendars and channel names written here
// and writes what they answered for the Swift port in macos/Harbor (Tests/HarborKitTests/Fixtures/sports.json).
// Nothing is asked of the internet: `answers` stands in for it, for both sides.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-sports-goldens.mjs
//
// The Swift tests only read the file; never edit it to make a test pass.

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { load } from "cheerio";

process.env.TZ = "America/New_York";
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
await import(path.join(root, "tests/_localstorage-stub.ts"));
const at = (p) => import(path.join(root, "src/lib/sports", p));
const NOW = Date.UTC(2026, 11, 23, 20, 0, 0);
Date.now = () => NOW;
const RealDate = Date;
globalThis.Date = class extends RealDate {
  constructor(...a) {
    super(...(a.length ? a : [NOW]));
  }
};

// ------------------------------------------------------------ the stand-in internet

const SITE = "https://site.api.espn.com/apis/site/v2/sports";
const WEB = "https://site.web.api.espn.com/apis";
const DB = "https://www.thesportsdb.com/api/v1/json/123";
const answers = {};
globalThis.fetch = async (url) => {
  const body = answers[String(url)];
  return body === undefined
    ? new Response("no", { status: 404 })
    : new Response(typeof body === "string" ? body : JSON.stringify(body), { status: 200 });
};

const iso = (h) => new RealDate(NOW + h * 3_600_000).toISOString().replace(".000Z", "Z");
const team = (id, name, abbr, extra = {}) => ({
  id: String(id),
  homeAway: extra.away ? "away" : "home",
  score: extra.score,
  winner: extra.winner,
  linescores: extra.lines,
  curatedRank: extra.rank ? { current: extra.rank } : undefined,
  records: extra.records,
  record: extra.record,
  type: "team",
  team: {
    id: String(id),
    displayName: name,
    shortDisplayName: name.split(" ").at(-1),
    abbreviation: abbr,
    logo: `https://img.example.com/${id}.png`,
    logos: [{ href: `https://img.example.com/l${id}.png` }],
  },
});
const status = (state, shortDetail, extra = {}) => ({
  ...extra,
  type: { state, shortDetail, detail: `${shortDetail} (long)` },
});
const event = (id, hours, state, detail, competitors, extra = {}, comp = {}) => ({
  id: String(id),
  date: iso(hours),
  name: extra.name ?? "Some event",
  shortName: "SE",
  ...extra,
  competitions: [
    { id: String(id), date: iso(hours), status: status(state, detail), competitors, ...comp },
  ],
});
const athlete = (id, name, order, extra = {}) => ({
  id: String(id),
  type: "athlete",
  order,
  winner: extra.winner,
  score: extra.score,
  linescores: extra.lines,
  possession: extra.serving,
  currentScore: extra.point,
  records: extra.records,
  statistics: extra.stats,
  athlete: {
    id: extra.noAthleteId ? undefined : String(id),
    displayName: name,
    shortName: `${name[0]}. ${name.split(" ").at(-1)}`,
    headshot: extra.photo ? { href: extra.photo } : undefined,
    flag: { href: "https://a.espncdn.com/i/teamlogos/countries/500/fra.png", alt: "France" },
  },
});

// ------------------------------------------------------------ scoreboards

const boards = {
  EPL: [
    event(
      "1",
      1,
      "pre",
      "4:00 PM",
      [team(10, "North City", "NOR"), team(11, "South Town", "SOU", { away: true })],
      {},
      {
        venue: { fullName: "City Ground" },
        broadcasts: [{ names: ["NBC", "Peacock"] }, {}],
      },
    ),
    event("2", -1, "in", "67'", [
      team(12, "East Rovers", "EAS", {
        score: "2",
        records: [{ type: "total", summary: "10-2-3" }],
      }),
      team(13, "West Albion", "WES", {
        away: true,
        score: { displayValue: "1", value: 1 },
        rank: 4,
      }),
    ]),
    event(
      "3",
      -30,
      "post",
      "FT",
      [
        team(10, "North City", "NOR", { score: 0, winner: false }),
        team(12, "East Rovers", "EAS", { away: true, score: 3, winner: true }),
      ],
      {},
      { round: { displayName: "Matchday 18" } },
    ),
    null,
    event("4", 2, "pre", "TBD", [team(1, "Only One", "ONE")]),
  ],
  NBA: [
    event("20", -1, "in", "Q3 4:12", [
      team(30, "River Hawks", "RIV", {
        score: "71",
        lines: [{ value: 25 }, { displayValue: "30", winner: true }, { value: 16, period: 3 }],
      }),
      team(31, "Lake Bears", "LAK", {
        away: true,
        score: "69",
        lines: [{ value: 20 }, { value: 29 }, {}],
      }),
    ]),
  ],
  UFC: [
    {
      id: "900",
      date: iso(50),
      name: "UFC 310: Alvarez vs Brandt",
      shortName: "UFC 310",
      venue: { displayName: "Desert Arena" },
      competitions: [
        {
          id: "1",
          date: iso(48),
          status: status("pre", "Sat 5 PM"),
          type: { text: "Lightweight" },
          competitors: [athlete(501, "Carl Dent", 2), athlete(502, "Eli Fox", 1)],
        },
        {
          id: "2",
          date: iso(50),
          status: status("pre", "Sat 7 PM"),
          type: { text: "Welterweight" },
          competitors: [
            athlete(503, "Juan Alvarez", 1, { records: [{ name: "overall", summary: "20-1-0" }] }),
            athlete(504, "Kurt Brandt", 2),
          ],
        },
        {
          id: "3",
          status: status("post", "Final"),
          competitors: [athlete(-1, "TBD One", 1), athlete(-2, "TBD Two", 2)],
        },
      ],
    },
  ],
  F1: [
    {
      id: "700",
      date: iso(-3),
      name: "Desert Grand Prix",
      competitions: [
        {
          id: "71",
          date: iso(-24),
          type: { abbreviation: "Qual" },
          status: status("post", "Final"),
          competitors: [athlete(1, "A One", 1)],
        },
        {
          id: "72",
          date: iso(-3),
          type: { abbreviation: "Race", text: "Race" },
          status: status("in", "Lap 20/57"),
          venue: { fullName: "Desert Circuit" },
          competitors: [
            athlete(3, "Third Man", 3),
            athlete(1, "First Man", 1, {
              photo: "https://a.espncdn.com/i/headshots/rpm/players/full/1.png",
            }),
            athlete(2, "Second Man", 2),
            athlete(11, "Late Man", 11),
            athlete(22, "Far Man", 22),
          ],
        },
      ],
    },
  ],
  TENNIS: [
    {
      id: "600",
      name: "Grand Slam Open",
      shortName: "GSO",
      date: iso(-2),
      major: true,
      venue: { displayName: "Big Park" },
      groupings: [
        {
          grouping: { id: "1", displayName: "Men's Singles" },
          competitions: [
            {
              id: "61",
              date: iso(-2),
              status: status("in", "2nd Set"),
              round: { displayName: "Final" },
              court: { displayName: "Centre" },
              format: { regulation: { periods: 5 } },
              type: { text: "Singles" },
              competitors: [
                athlete(81, "Ace Server", 1, {
                  serving: true,
                  point: "40",
                  lines: [{ value: 7, winner: true, tiebreak: 7 }, { value: 3 }],
                }),
                athlete(82, "Bo Baseline", 2, {
                  serving: false,
                  point: "15",
                  lines: [{ value: 6, winner: false, tiebreak: 5 }, { value: 4 }],
                }),
              ],
            },
            {
              id: "62",
              date: iso(30),
              status: status("pre", "Fri"),
              competitors: [athlete(83, "TBD", 1), athlete(84, "Known Man", 2)],
            },
          ],
        },
        {
          grouping: { id: "2", displayName: "Women's Singles" },
          competitions: [
            { id: "63", competitors: [athlete(85, "A Woman", 1), athlete(86, "B Woman", 2)] },
          ],
        },
        {
          grouping: { id: "3", displayName: "Men's Doubles" },
          competitions: [
            {
              id: "64",
              date: iso(-1),
              status: status("post", "Final"),
              competitors: [
                {
                  id: "d1",
                  type: "team",
                  homeAway: "home",
                  winner: true,
                  linescores: [
                    { value: 6, winner: true },
                    { value: 6, winner: true },
                  ],
                  roster: {
                    displayName: "One / Two",
                    shortDisplayName: "O/T",
                    athletes: [
                      {
                        athlete: {
                          id: 1,
                          displayName: "One",
                          flag: { href: "https://x.example.com/f.png" },
                        },
                      },
                      { displayName: "Two" },
                    ],
                  },
                },
                {
                  id: "d2",
                  type: "team",
                  homeAway: "away",
                  linescores: [{ value: 3 }, { value: 2 }],
                  roster: { displayName: "Three / Four" },
                },
              ],
            },
          ],
        },
      ],
    },
    {
      id: "601",
      name: "Small Challenger",
      competitions: [{ id: "1", competitors: [athlete(1, "X", 1), athlete(2, "Y", 2)] }],
    },
  ],
  GOLF: [
    {
      id: "800",
      name: "Links Classic",
      date: iso(-10),
      competitions: [
        {
          id: "80",
          date: iso(-10),
          status: status("in", "Round 2"),
          competitors: [
            athlete(5, "Low Score", 1, { score: "-9" }),
            athlete(6, "Next Best", 2, { score: "-7" }),
            athlete(7, "", 3),
            athlete(8, "Also Ran", 4),
          ],
        },
      ],
    },
  ],
  NFL: [
    event(
      "40",
      26,
      "pre",
      "Thu 9:00 PM",
      [team(50, "Iron Works", "IRO"), team(51, "Salt Flats", "SAL", { away: true })],
      {},
      { venue: { fullName: "The Forge" }, broadcasts: [{ names: ["Prime Video"] }] },
    ),
  ],
};
const { LEAGUES } = await at("espn-leagues.ts");
const hub = await at("hub-data.ts");
const { parseEvents } = await at("espn-parse.ts");
const league = (key) =>
  hub.HUB_LEAGUES.find((l) => l.key === key) ?? LEAGUES.find((l) => l.key === key);
const golf = LEAGUES.find((l) => l.group === "golf").key;
boards[golf] = boards.GOLF;
delete boards.GOLF;
const scoreboards = Object.entries(boards).map(([key, events]) => ({
  key,
  events,
  games: parseEvents(events, league(key)),
}));

// ------------------------------------------------------------ TheSportsDB and OpenDota

const dbLeague = hub.HUB_LEAGUES.find(
  (l) => /^\d+$/.test(l.path) && l.group !== "boxing" && l.key !== "BOXING",
);
const dbKeys = hub.HUB_LEAGUES.filter((l) => /^\d+$/.test(l.path))
  .slice(0, 6)
  .map((l) => l.key);
const dbEvents = [
  {
    idEvent: "1001",
    strEvent: "North vs South",
    strHomeTeam: "North",
    strAwayTeam: "South",
    idHomeTeam: "1",
    idAwayTeam: "2",
    intHomeScore: "3",
    intAwayScore: "1",
    strStatus: "FT",
    dateEvent: "2026-12-23",
    strTime: "19:00:00",
    strTimestamp: "2026-12-23T19:00:00",
    strVenue: "Old Park",
    strHomeTeamBadge: "https://x.example.com/n.png",
    strThumb: "https://x.example.com/t.jpg",
    strPoster: "https://x.example.com/p.jpg",
    intRound: "4",
    strTVStation: "Sky Sports",
  },
  {
    idEvent: "1002",
    strEvent: "Round 7",
    strHomeTeam: null,
    strAwayTeam: null,
    intHomeScore: null,
    intAwayScore: null,
    strStatus: "NS",
    dateEvent: "2026-12-24",
    strTime: null,
    strTimestamp: null,
    strVenue: "",
    strThumb: null,
  },
  {
    idEvent: "1003",
    strEvent: "East vs West",
    strHomeTeam: "East",
    strAwayTeam: "West",
    intHomeScore: "1",
    intAwayScore: "1",
    strStatus: "2H",
    strProgress: "71",
    dateEvent: "2026-12-23",
    strTime: "19:30:00",
    strTimestamp: "2026-12-23T19:30:00+00:00",
  },
  {
    idEvent: "1004",
    strEvent: "Late vs Off",
    strHomeTeam: "Late",
    strAwayTeam: "Off",
    strPostponed: "yes",
    strStatus: "Postponed",
    dateEvent: "2026-12-26",
    strTime: "00:00:00",
  },
];
const dbCases = dbKeys.map((key) => ({
  key,
  games: hub.parseDbEvents(structuredClone(dbEvents), league(key)),
}));
const { parseDotaMatches } = await at("opendota.ts");
const dota = {
  done: [
    {
      match_id: 1,
      start_time: Math.floor(NOW / 1000) - 7200,
      duration: 2400,
      radiant_name: "Red",
      dire_name: "Blue",
      radiant_team_id: 5,
      dire_team_id: 6,
      radiant_score: 30,
      dire_score: 22,
      radiant_win: true,
      league_name: "Big Cup",
      leagueid: 9,
      series_id: 77,
      series_type: 1,
    },
    { match_id: 2, start_time: null, radiant_name: null, dire_name: "Blue" },
  ],
  live: [
    {
      match_id: 3,
      activate_time: Math.floor(NOW / 1000) - 900,
      game_time: 800,
      team_name_radiant: "Red",
      team_name_dire: "Blue",
      team_id_radiant: 5,
      team_id_dire: 6,
      radiant_score: 4,
      dire_score: 9,
      league_id: 9,
      last_update_time: Math.floor(NOW / 1000) - 20,
    },
    {
      match_id: 4,
      activate_time: Math.floor(NOW / 1000) - 900,
      team_name_radiant: "",
      team_name_dire: "",
    },
  ],
};
const dotaCases = {
  ...dota,
  games: parseDotaMatches(dota.done, false),
  liveGames: parseDotaMatches(dota.live, true),
};
const soccer = [
  {
    ...event(
      "5",
      1,
      "pre",
      "4 PM",
      [team(1, "A Side", "AAA"), team(2, "B Side", "BBB", { away: true })],
      {},
      { altGameNote: "English Premier League, Matchday 3" },
    ),
  },
  {
    ...event(
      "6",
      1,
      "pre",
      "4 PM",
      [team(1, "C Side", "CCC"), team(2, "D Side", "DDD", { away: true })],
      {},
      { altGameNote: "LALIGA" },
    ),
  },
  {
    ...event(
      "7",
      1,
      "pre",
      "4 PM",
      [team(1, "E Side", "EEE"), team(2, "F Side", "FFF", { away: true })],
      {},
      { altGameNote: "Unheard Of League" },
    ),
  },
];

// ------------------------------------------------------------ asking for slices

const today = "20261223";
answers[`${SITE}/soccer/eng.1/scoreboard?dates=20261223&limit=200`] = { events: boards.EPL };
answers[`${SITE}/soccer/eng.1/scoreboard?dates=202612&limit=200`] = { events: boards.EPL };
answers[`${SITE}/soccer/eng.1/scoreboard?dates=202701&limit=200`] = {
  events: [
    event("9", 24 * 20, "pre", "Jan", [
      team(10, "North City", "NOR"),
      team(13, "West Albion", "WES", { away: true }),
    ]),
  ],
};
answers[`${SITE}/basketball/nba/scoreboard?dates=20261222&limit=1000`] = { events: [] };
answers[`${SITE}/basketball/nba/scoreboard?dates=20261223&limit=1000`] = { events: boards.NBA };
answers[`${SITE}/basketball/nba/scoreboard?dates=20261224&limit=1000`] = {
  events: [{ ...boards.NBA[0], name: "Later" }],
};
answers[`${SITE}/mma/ufc/scoreboard?dates=2026&limit=200`] = { events: boards.UFC };
answers[`${SITE}/mma/ufc/scoreboard?dates=2026&limit=1000`] = { events: boards.UFC };
answers[`${SITE}/tennis/atp/scoreboard?dates=20261223&limit=200`] = { events: boards.TENNIS };
answers[`${SITE}/soccer/all/scoreboard?dates=20261223&limit=1000`] = { events: soccer };
answers["https://api.opendota.com/api/proMatches"] = dota.done;
answers["https://api.opendota.com/api/live"] = dota.live;
for (const d of ["2026-12-23", "2026-12-24"])
  answers[`${DB}/eventsday.php?d=${d}&l=${dbLeague.path}`] = {
    events: d.endsWith("23") ? dbEvents.slice(0, 1) : null,
  };
answers[`${DB}/eventsnextleague.php?id=${dbLeague.path}`] = { events: dbEvents };
const { liveDateRange } = await at("live-schedule.ts");
const sliceKeys = [
  `EPL@${today}@day`,
  `EPL@${today}@upcoming`,
  `NBA@${liveDateRange(today)}@live`,
  `UFC@${today}@upcoming`,
  `TENNIS@${today}@day`,
  `SOCCER_ALL@${today}@day`,
  `DOTA2@${today}@day`,
  `${dbLeague.key}@${today}@day`,
  `${dbLeague.key}@${today}@upcoming`,
  `NFL@${today}@day`,
  `NOPE@${today}@day`,
];
const slices = [];
for (const key of sliceKeys) {
  // The TheSportsDB pacer waits real seconds between calls; it is only a few.
  slices.push({
    key,
    games: await hub.fetchHubSlice(key, new AbortController().signal).catch(() => null),
  });
}

// ------------------------------------------------------------ days, one list, what comes first

const { mergeSlices, eventCards } = await at("hub-cache.ts");
const discovery = await at("hub-discovery.ts");
const live = await at("live-schedule.ts");
const personal = await at("personalization.ts");
const { hotEvents } = await at("hot-events.ts");
const { matchCardContext } = await at("card-context.ts");
const { sortGames } = await at("favourites.ts").then(async (m) => ({
  sortGames: m.sortGames ?? (await at("espn-scoreboard.ts")).sortGames,
}));
const pool = [...scoreboards.flatMap((b) => b.games), ...dbCases[0].games, ...dotaCases.games];
const days = ["20261223", "20260101", "20261231", "20260308", "20261101"].map((d) => ({
  day: d,
  plus: hub.addDays(d, 1),
  minus: hub.addDays(d, -7),
  months: hub.monthStamps(d, 30),
  live: liveDateRange(d),
  stamp: hub.dayStamp(new Date(+d.slice(0, 4), +d.slice(4, 6) - 1, +d.slice(6))),
}));
const splits = [
  { at: 5, games: pool.slice(0, 9) },
  { at: 2, games: pool.slice(5) },
  { at: 9, games: [{ ...pool[3], detail: "later" }] },
];
const lists = {
  pool,
  splits,
  merged: mergeSlices(splits),
  cards: eventCards(pool),
  sorted: sortGames(pool),
  varied: discovery.diverseEvents(pool, 6),
  featured: discovery.featuredEvents(
    pool.filter((g) => g.state === "in"),
    pool.filter((g) => g.state === "pre"),
  ),
  hot: hotEvents(pool, NOW).map((h) => ({ ...h, game: h.game.id })),
  context: pool.map((g) => matchCardContext(g, NOW)),
  liveKeys: live.liveScoreboardKeys(hub.HUB_LEAGUES),
};
const catalog = hub.HUB_LEAGUES;
const scopes = [
  [["EPL", "NBA", "F1"], "all", false, ""],
  [["EPL", "NBA", "F1"], "soccer", false, "EPL"],
  [["EPL"], "basketball", false, ""],
  [["EPL"], "basketball", true, ""],
  [["EPL"], "basketball", true, "NBA"],
  [[], "all", false, ""],
].map(([selected, group, browsing, one]) => {
  const s = personal.sportsSelectionScope(catalog, selected, group, browsing, one);
  return {
    selected,
    group,
    browsing,
    one,
    answer: {
      ...s,
      groups: [...(s.groups ?? s.selectedGroups ?? [])].sort(),
      options: (s.options ?? s.leagueOptions ?? []).map((l) => l.key),
    },
  };
});

// ------------------------------------------------------------ the viewer's channels

const matchEvent = (await at("event-match.ts")).eventChannelEvidence;
const iptv = await at("iptv-match.ts");
const names = [
  "UK: Sky Sports Main Event FHD",
  "UK | Sky Sports Premier League HD",
  "US: NBC HD",
  "US (NBA) River Hawks vs Lake Bears",
  "NBA 01: Lake Bears @ River Hawks (8:00pm)",
  "US: ESPN 2 HD",
  "FR: beIN Sports 1",
  "beIN SPORTS 1 4K AR",
  "North City v South Town",
  "EPL 3 | North City vs South Town | 16:00",
  "UFC 310 PPV",
  "UFC 309 PPV",
  "TNT Sports 1 UHD",
  "CNBC",
  "NBC Sports Bay Area",
  "Peacock Event 12",
  "ES: DAZN F1",
  "Formula 1: Desert Grand Prix",
  "Cooking Channel",
  "Movies 24/7",
  "NBA TV",
  "US: NBA League Pass 4",
  "Tennis Channel",
  "ARENA SPORT 1",
  "PT: Sport TV 1",
  "Prime Video: Iron Works vs Salt Flats",
  "North City TV",
];
const channels = names.map((name, i) => ({
  id: `s:${i}`,
  name,
  group: i % 4 === 0 ? "Sports" : i % 4 === 1 ? "UK | Sports" : "Other",
  url: `http://host.example.com/${i}`,
  attrs: {},
}));
const index = iptv.buildSportsChannelIndex(channels);
const matchGames = [boards.EPL[0], boards.EPL[1]]
  .map((e) => parseEvents([e], league("EPL"))[0])
  .concat(
    parseEvents(boards.NBA, league("NBA")),
    parseEvents(boards.UFC, league("UFC")),
    parseEvents(boards.F1, league("F1")),
    parseEvents(boards.NFL, league("NFL")),
  );
const matching = {
  channels,
  prepared: index.channels.map((c) => c.channel.id),
  normal: names.map(iptv.normalizeChannelName),
  chips: names.map(iptv.channelChipLabel),
  games: matchGames.map((game) => ({
    game,
    evidence: names.map((n) => matchEvent(game, n)),
    matches: iptv
      .matchChannelsForGame(game, index, { limit: 10 })
      .map((m) => ({ id: m.channel.id, tier: m.tier, score: m.score, attached: m.attached })),
    attached: iptv
      .matchChannelsForGame(game, index, { limit: 4, attachedIds: ["s:26", "s:7"] })
      .map((m) => ({ id: m.channel.id, tier: m.tier, score: m.score, attached: m.attached })),
  })),
  search: ["sky", "bein 1", "", "zzz"].map((q) => ({
    q,
    ids: iptv.searchSportsChannels(index, q, 5).map((r) => r.channel.id),
  })),
};

// ------------------------------------------------------------ a match's page

const { fetchMatchSummary } = await at("espn-summary.ts");
const header = (state, a, b, extra = {}) => ({
  competitions: [
    {
      id: "h",
      date: iso(-1),
      status: status(state, "Now", { displayClock: "4:12", period: 3 }),
      competitors: [a, b],
      ...extra,
    },
  ],
});
const person = (id, name, extra = {}) => ({
  athlete: {
    id: String(id),
    displayName: name,
    jersey: extra.no,
    headshot: extra.photo ? { href: extra.photo } : undefined,
    position: { abbreviation: extra.pos ?? "MF" },
  },
  ...extra.row,
});
const summaries = {
  EPL: {
    header: header(
      "in",
      team(12, "East Rovers", "EAS", { score: "2" }),
      team(13, "West Albion", "WES", { away: true, score: "1" }),
    ),
    rosters: [
      {
        homeAway: "home",
        formation: "4-3-3",
        team: { id: "12" },
        roster: [
          person(1, "Keeper", { no: "1", pos: "G", row: { starter: true, formationPlace: "1" } }),
          person(2, "Striker", {
            row: {
              jersey: "9",
              starter: true,
              formationPlace: "9",
              subbedOut: true,
              stats: [
                { name: "totalGoals", value: 2 },
                { name: "yellowCards", value: 1 },
              ],
            },
          }),
          null,
          person(3, "Bench", { row: { subbedIn: true } }),
        ],
      },
      { homeAway: "away", team: { id: "13" }, roster: [] },
    ],
    boxscore: {
      teams: [
        {
          team: { id: "12" },
          statistics: [
            { name: "possessionPct", displayValue: "61", label: "Possession" },
            { name: "totalShots", displayValue: "14", label: "SHOTS" },
            { name: "foulsCommitted", displayValue: "7", label: "Fouls" },
          ],
        },
        {
          team: { id: "13" },
          statistics: [
            { name: "possessionPct", displayValue: "39", label: "Possession" },
            { name: "wonCorners", displayValue: "3", label: "Corner Kicks" },
          ],
        },
      ],
    },
    keyEvents: [
      {
        id: "k1",
        type: { text: "Goal - Header" },
        clock: { displayValue: "12'" },
        shortText: "Striker Goal",
        team: { id: "12" },
        participants: [{ athlete: { displayName: "Striker" } }],
      },
      { id: "k2", type: { text: "Yellow Card" }, text: "A foul" },
      { type: { text: "Substitution" } },
      { id: "k4", type: { text: "Kickoff" }, text: "Start" },
    ],
  },
  NBA: {
    header: header(
      "in",
      team(30, "River Hawks", "RIV", {
        score: "71",
        lines: [{ displayValue: "25" }, { displayValue: "30" }],
      }),
      team(31, "Lake Bears", "LAK", { away: true, score: "69" }),
    ),
    boxscore: {
      teams: [
        {
          team: { id: "30" },
          statistics: [{ name: "fieldGoals", displayValue: "20-40", label: "FG" }],
        },
        {
          team: { id: "31" },
          statistics: [{ name: "fieldGoals", displayValue: "19-44", label: "FG" }],
        },
      ],
      players: [
        {
          team: { id: "30" },
          statistics: [
            {
              name: "starters",
              labels: ["MIN", "PTS", "REB"],
              descriptions: ["Minutes", "Points"],
              athletes: [
                {
                  ...person(5, "Guard One", { pos: "G" }),
                  starter: true,
                  active: true,
                  stats: ["31", "22", "4"],
                },
                { ...person(6, "Sat Out"), didNotPlay: true, stats: [] },
              ],
            },
          ],
        },
      ],
    },
  },
  NFL: {
    header: header(
      "in",
      team(50, "Iron Works", "IRO", { score: "7" }),
      team(51, "Salt Flats", "SAL", { away: true, score: "3" }),
    ),
    situation: { down: 3, distance: 7, yardLine: 34, possession: "51", possessionText: "IRO 34" },
    drives: {
      previous: [
        {
          plays: [
            {
              id: "1",
              sequenceNumber: "10",
              text: "Run for 3",
              period: { number: 1 },
              clock: { displayValue: "14:20" },
              start: { team: { id: "50" } },
            },
          ],
        },
      ],
      current: {
        plays: [
          {
            id: "3",
            sequenceNumber: "30",
            text: "Pass",
            period: { number: 5 },
            clock: { displayValue: "9:00" },
            team: { id: "51" },
          },
          { id: "2", sequenceNumber: "20", shortText: "Kick", period: { number: 2 } },
          { id: "9" },
        ],
      },
    },
  },
};
const baseballKey = LEAGUES.find((l) => l.group === "baseball").key;
const cricketKey = LEAGUES.find((l) => l.group === "cricket")?.key;
summaries[baseballKey] = {
  header: header(
    "in",
    team(60, "Tall Trees", "TAL", { score: "2" }),
    team(61, "Low Hills", "LOW", { away: true, score: "4" }),
  ),
  situation: {
    balls: 2,
    strikes: 1,
    outs: 2,
    pitcher: { playerId: 7 },
    batter: { playerId: 8 },
    onFirst: { playerId: 9 },
    onThird: true,
  },
  rosters: [
    {
      homeAway: "home",
      team: { id: "60" },
      roster: [
        person(7, "Pitch Man", { pos: "P", row: { batOrder: 0, starter: true } }),
        person(8, "Bat Man", { pos: "CF", row: { batOrder: 3, starter: true } }),
      ],
    },
  ],
};
if (cricketKey)
  summaries[cricketKey] = {
    header: header(
      "in",
      team(70, "Coast Eleven", "COA", { score: "180/4" }),
      team(71, "Plain Eleven", "PLA", { away: true, score: "" }),
    ),
    rosters: [
      {
        homeAway: "home",
        team: { id: "70" },
        roster: [
          person(1, "Open Er"),
          person(2, "Two Down", {
            row: {
              linescores: [
                {
                  period: 1,
                  statistics: {
                    categories: [
                      {
                        stats: [
                          { name: "inningsNumber", value: 1 },
                          { name: "batted", value: 1 },
                          { name: "runs", displayValue: "44", value: 44 },
                          { name: "battingPosition", value: 2 },
                        ],
                      },
                    ],
                  },
                },
              ],
            },
          }),
        ],
      },
    ],
    matchcards: [
      {
        headline: "Batting",
        teamName: "COA",
        inningsNumber: "1",
        total: "180/4",
        playerDetails: [
          {
            playerID: "1",
            runs: "90",
            ballsFaced: "60",
            fours: "8",
            sixes: "2",
            dismissal: "not out",
          },
        ],
      },
      {
        headline: "Partnerships",
        teamName: "COA",
        inningsNumber: "1",
        playerDetails: [
          {
            partnershipWicketName: "1st",
            player1Name: "Open Er",
            player2Name: "Two Down",
            partnershipRuns: "77",
            player1Runs: "40",
          },
        ],
      },
    ],
  };
answers["https://sports.core.api.espn.com/v2/sports/mma/leagues/ufc/athletes/503"] = {
  age: 31,
  displayHeight: "5' 11\"",
  displayWeight: "170 lbs",
  stance: { text: "Orthodox" },
  images: [{ href: "https://a.espncdn.com/x.png" }],
};
answers[`${SITE}/tennis/atp/scoreboard?dates=20261223`] = { events: boards.TENNIS };
const details = [];
for (const [key, body] of Object.entries(summaries)) {
  answers[`${SITE}/${league(key).path}/summary?event=77`] = body;
  details.push({
    key,
    id: "77",
    startMs: 0,
    detail: await fetchMatchSummary(league(key).tag, "77"),
  });
}
details.push({
  key: "UFC",
  id: "900|2",
  startMs: NOW,
  detail: await fetchMatchSummary("UFC", "900|2", NOW),
});
details.push({
  key: "TENNIS",
  id: "600|61",
  startMs: NOW,
  detail: await fetchMatchSummary(league("TENNIS").tag, "600|61", NOW),
});
details.push({
  key: "UFC",
  id: "900|9",
  startMs: NOW,
  detail: await fetchMatchSummary("UFC", "900|9", NOW),
});

// ------------------------------------------------------------ tables, meetings, teams

const { fetchStandings } = await at("standings.ts");
const stat = (name, value, displayValue, abbreviation) => ({
  name,
  value,
  displayValue,
  abbreviation,
  displayName: name,
});
answers[`${WEB}/v2/sports/soccer/eng.1/standings`] = {
  name: "Top Division",
  season: { year: 2026, displayName: "2026-27" },
  children: [
    {
      id: "1",
      name: "Table",
      standings: {
        entries: [
          {
            team: {
              id: "13",
              displayName: "West Albion",
              abbreviation: "WES",
              logos: [{ href: "https://x.example.com/w.png" }],
            },
            note: { description: "Relegation" },
            stats: [
              stat("points", 9, "9", "P"),
              stat("rank", 2, "2", "R"),
              stat("wins", 2, "2", "W"),
              stat("pointDifferential", -3, "-3", "GD"),
              stat("odd", undefined, "", "O"),
            ],
          },
          {
            team: {
              id: "12",
              displayName: "East Rovers",
              abbreviation: "EAS",
              logo: "https://x.example.com/e.png",
            },
            stats: [
              stat("gamesPlayed", 10, "10", "GP"),
              stat("points", 25, "25", "P"),
              stat("rank", 1, "1", "R"),
              stat("overall", undefined, "8-1-1", "ALL"),
              stat("streak", 3, "W3", "S"),
            ],
          },
        ],
      },
    },
  ],
};
answers[`${WEB}/v2/sports/racing/f1/standings`] = {
  name: "Drivers",
  standings: {
    seasonDisplayName: "2026",
    entries: [
      {
        athlete: {
          id: "5",
          displayName: "First Man",
          flag: { href: "https://a.espncdn.com/f.png" },
          headshot: { href: "https://a.espncdn.com/i/headshots/rpm/players/full/5.png" },
        },
        stats: [stat("championshipPts", 400, "400", "PTS")],
      },
      { athlete: {} },
    ],
  },
};
const tables = [];
for (const key of ["EPL", "F1", "NBA"])
  tables.push({ tag: league(key).tag, table: await fetchStandings(league(key).tag) });
const { fetchHeadToHead } = await at("h2h.ts");
const met = (id, hours, state, a, b, season) => ({
  ...event(
    id,
    hours,
    state,
    state === "post" ? "FT" : "Soon",
    [a, b],
    {},
    { venue: { fullName: "Ground" } },
  ),
  season: { year: season },
});
answers[`${WEB}/site/v2/sports/soccer/eng.1/teams/12/schedule`] = {
  team: { id: "12", displayName: "East Rovers", abbreviation: "EAS", logo: "e.png" },
  requestedSeason: { year: 2026, displayName: "2026-27" },
  events: [
    met(
      "a",
      -100,
      "post",
      team(12, "East Rovers", "EAS", { score: { value: 2, displayValue: "2" }, winner: true }),
      team(13, "West Albion", "WES", { away: true, score: { value: 1, displayValue: "1" } }),
      2026,
    ),
    met(
      "b",
      500,
      "pre",
      team(13, "West Albion", "WES"),
      team(12, "East Rovers", "EAS", { away: true }),
      2026,
    ),
    met(
      "c",
      -50,
      "post",
      team(12, "East Rovers", "EAS", { score: "1" }),
      team(10, "North City", "NOR", { away: true, score: "1" }),
      2026,
    ),
  ],
};
answers[`${WEB}/site/v2/sports/soccer/eng.1/teams/12/schedule?season=2025`] = {
  team: { id: "12" },
  season: { year: 2025 },
  events: [
    met(
      "d",
      -9000,
      "post",
      team(13, "West Albion", "WES", { score: "2" }),
      team(12, "East Rovers", "EAS", { away: true, score: "2" }),
      2025,
    ),
  ],
};
const meetings = await fetchHeadToHead(league("EPL").tag, "12", "13");
const favourites = await at("favourites.ts");
answers[`${SITE}/soccer/eng.1/teams?limit=1000`] = {
  sports: [
    {
      leagues: [
        {
          teams: [
            {
              team: {
                id: "13",
                displayName: "West Albion",
                shortDisplayName: "West",
                abbreviation: "WES",
                logos: [{ href: "https://x.example.com/w.png" }],
              },
            },
            {
              team: {
                id: 12,
                displayName: "East Rovers",
                abbreviation: "EAS",
                logo: "javascript:x",
              },
            },
            { team: { id: "12", displayName: "Twice" } },
            { team: { displayName: "No id" } },
          ],
        },
      ],
    },
  ],
};
answers[`https://site.api.espn.com/apis/v2/sports/basketball/nba/standings`] = {
  children: [
    {
      children: [
        {
          standings: {
            entries: [{ team: { id: "30", displayName: "River Hawks", abbreviation: "RIV" } }],
          },
        },
      ],
    },
  ],
};
answers[`${SITE}/soccer/eng.1/teams/12/schedule`] =
  answers[`${WEB}/site/v2/sports/soccer/eng.1/teams/12/schedule`];
const { parseCatalogTeams } = await at("team-catalog.ts");
const dbTeams = {
  teams: [
    {
      idTeam: "7",
      strTeam: "Db Side",
      idLeague: "1",
      idLeague3: dbLeague.path,
      strAlternate: "Dbs, The Side; Dbs",
      strTeamShort: "DBS",
      strBadge: "https://x.example.com/b.png",
    },
    { idTeam: "8", strTeam: "Other", idLeague: "1" },
  ],
};
const teams = {
  board: await favourites.fetchLeagueTeams("EPL"),
  table: await favourites.fetchLeagueTeams("NBA"),
  none: await favourites.fetchLeagueTeams("NFL"),
  db: { key: dbLeague.key, data: dbTeams, teams: parseCatalogTeams(dbTeams, dbLeague) },
  schedule: sortGames(await favourites.fetchTeamSchedule("EPL", "12")),
};
const rovers = {
  id: "12",
  leagueKey: "EPL",
  group: "soccer",
  name: "East Rovers",
  abbr: "EAS",
  logo: "",
};
const own = teams.schedule;
teams.form = {
  outcomes: own.map((g) => favourites.outcomeFor(g, rovers)),
  recent: favourites.recentForm(own, rovers),
};

// ------------------------------------------------------------ promoters' calendars

const wrap = ($, nodes) => ({
  get textContent() {
    return nodes.text();
  },
  getAttribute: (n) => nodes.attr(n) ?? null,
  querySelector: (s) => {
    const f = nodes.find(s).first();
    return f.length ? wrap($, f) : null;
  },
  querySelectorAll: (s) =>
    nodes
      .find(s)
      .toArray()
      .map((n) => wrap($, $(n))),
  closest: (s) => {
    const f = nodes.closest(s);
    return f.length ? wrap($, f) : null;
  },
});
globalThis.document = {
  createElement() {
    let html = "";
    return {
      set innerHTML(v) {
        html = v;
      },
      get content() {
        const $ = load(html);
        return wrap($, $.root());
      },
    };
  },
};
const boxing = await at("providers/boxing-schedule.ts");
const partners = await at("providers/boxing-partners.ts");
const { parseOneCalendar } = await at("providers/one-schedule.ts");
const { parsePbcDetail } = await at("boxing-pbc-detail.ts");
const { parseQueensberryDetail } = await at("boxing-queensberry-detail.ts");
const MR = "https://www.matchroomboxing.com",
  PBC = "https://www.premierboxingchampions.com",
  QB = "https://queensberry.co.uk";
const pages = {
  one: `<html><body><!-- <div class="simple-post-card is-event">no</div> --><section id="upcoming-events-section"><div class="simple-post-card is-event"><img src="https://cdn.onefc.com/a.jpg?w=1&amp;h=2"><a class="title" href="https://www.onefc.com/events/one-night-41/"><h3>ONE Night 41: A &amp; B</h3></a><div data-timestamp="1798329600"></div><div class="location"> Lumpinee, Bangkok </div></div><div class="simple-post-card is-event"><a class="title" href="https://elsewhere.example.com/events/x/">Bad</a><i data-timestamp="1798329600"></i></div></section><section id="past-events-section"><div class="simple-post-card is-event wide"><a class="title" href="https://www.onefc.com/events/one-old/">Old</a><i data-timestamp="1790000000"></i></div></section></body></html>`,
  matchroom: `<section class="events-upcoming"><div class="fight-card"><a href="${MR}/events/hed-vs-bro/" title="Hed vs Bro">See</a><span class="location">Big Hall,\n Town</span><div class="image"><img data-src="${MR}/app/uploads/h.jpg"></div></div><div class="fight-card"><a href="${MR}/events/fight-night-iv/" title="TBC vs TBC">x</a></div><div class="fight-card"><a href="/events/relative/">no</a></div></section><section class="events-previous"><div class="fight-card"><a href="${MR}/events/old/">no</a></div></section>`,
  matchroomA: `<link rel="canonical" href="${MR}/events/hed-vs-bro/"><section class="single-event-hero"><div class="event-details"><p class="date">Saturday 26 December 2026</p><div class="boxer-1"><span class="first-name">John</span><span class="last-name">Hed</span><img class="main" src="${MR}/app/uploads/j.png"><div class="record"><p>W 11<p>L 0</div></div><div class="boxer-2"><span class="first-name">Pat</span><span class="last-name">Bro</span></div></div></section><a href='https://www.dazn.com/'>DAZN</a>`,
  matchroomB: `<link rel=canonical href="${MR}/events/fight-night-iv/"><section class="single-event-hero"><div class="event-details"><p class="date">Sat 2 January 2027</p><div class="boxer-1"><span class="first-name">TBC</span></div></div></section>`,
  pbc: `<div class="fight-row"><h4 class="schedule-date"><span><abbr>Sat</abbr>,</span> <span><abbr>Dec</abbr></span> 26, 2026 <span class="time">8PM <abbr>ET</abbr> / 5PM <abbr>PT</abbr></span></h4><h2><a href="/x"><span>Isa Cru</span><em>vs</em><span>Nes Bra</span></a></h2><li class="arena">Arena, City</li><a href="/fight-night-december-26-2026">View</a></div><div class="fight-row"><h4 class="schedule-date">Sun, Jan 3, 2027</h4><h2><a><span>One Man</span><span>Two Man</span></a></h2><a href="/fight-night-january-3-2027?x=1">View</a></div><div class="fight-row"><h2></h2></div>`,
  pbcA: `<link rel="canonical" href="${PBC}/fight-night-december-26-2026"><div class="fight-image"><img src="/sites/default/files/styles/fight_315x315/public/BioImage_Isa.jpg?itok=1" alt="ISA  CRU fighter profile"></div><div class="fight-image"><img src="https://bad.example.com/BioImage_B.jpg" alt="Nes Bra fighter profile"></div>`,
  queensberry: `<div class="upcoming-events-blocks"><div><img src="//queensberry.co.uk/cdn/shop/files/Home.jpg?v=1"></div><h3>Homestretch</h3><div class="upcoming-first-icon-text">Saturday, 26 December 2026</div><div class="upcoming-second-icon-text">Hall, Town</div><div class="upcoming-first-btn"><a href="/pages/lia-dav-vs-nat-col">Info</a></div></div>`,
  queensberryA: `<link rel="canonical" href="${QB}/pages/lia-dav-vs-nat-col"><div class="custom-banner-content"><h2><span>-Lia-</span>\nDav</h2><h2><span>-Nat-</span>\nCol 2</h2></div><section id="id-fighter-result"><div class="fighter-result-info-image-content"><img src="//queensberry.co.uk/cdn/shop/files/L.png?v=2"><h3><span>Heavy</span>\nLia Dav</h3></div><div class="fighter-result-info-image-content"><h3><span>Heavy</span> Nat Col</h3></div></section>`,
};
const cards = boxing.parseMatchroomCards(pages.matchroom);
const pbc = partners.parsePbcCalendar(pages.pbc),
  qb = partners.parseQueensberryCalendar(pages.queensberry);
const official = [
  boxing.parseMatchroomEvent(pages.matchroomA, cards[0]),
  boxing.parseMatchroomEvent(pages.matchroomB, cards[1]),
  ...pbc,
  ...qb,
];
const supplement = hub.parseDbEvents(
  [
    {
      idEvent: "b1",
      strEvent: "Hed vs Bro",
      strHomeTeam: "Hed",
      strAwayTeam: "Bro",
      dateEvent: "2026-12-26",
      strTime: "22:00:00",
      strThumb: "https://x.example.com/t.jpg",
    },
    { idEvent: "b2", strEvent: "Isa Cru vs Nes Bra", dateEvent: "2027-02-20", strTime: "22:00:00" },
  ],
  league("BOXING"),
);
const calendars = {
  pages,
  one: parseOneCalendar(pages.one),
  cards,
  matchroom: official.slice(0, 2),
  pbc,
  pbcA: parsePbcDetail(pages.pbcA, pbc[0]),
  queensberry: qb,
  queensberryA: parseQueensberryDetail(pages.queensberryA, qb[0]),
  addresses: official.map(boxing.officialBoxingUrl),
  supplement,
  merged: boxing.mergeBoxingGames(structuredClone(official), supplement),
  dates: [
    "Saturday, 26 September 2026",
    "Sat, Sep 19, 2026",
    "31 February 2026",
    "09/10/26",
    "5 May 1999",
  ].map((d) => ({
    d,
    iso: partners.boxingCalendarDate(d) ?? null,
    inside: boxing.publishedBoxingDate(d) ?? null,
  })),
  times: [
    ["2026-09-19", "8PM ET / 5PM PT"],
    ["2026-12-19", "8:30PM ET"],
    ["2026-03-08", "2:30AM ET"],
    ["2026-09-19", "8PM CT"],
    ["2026-09-19", "12AM ET"],
  ].map(([d, time]) => ({ d, time, ms: partners.boxingEasternTime(d, time) ?? null })),
};

// ------------------------------------------------------------ the viewer's own API-Sports key

const { createApiSportsProvider } = await at("providers/api-sports.ts");
const sides = {
  home: { id: 1, name: "Home", logo: "https://x.example.com/h.png" },
  away: { id: 2, name: "Away" },
};
const ts = NOW / 1000;
const account = {
  "https://v3.football.api-sports.io/fixtures?date=2026-12-23": [
    {
      fixture: { id: 100, timestamp: ts - 1200, status: { short: "1H", elapsed: 23 } },
      league: { id: 233 },
      teams: sides,
      goals: { home: 1, away: 0 },
    },
    {
      fixture: { id: 101, timestamp: ts - 90000, status: { short: "PEN" } },
      league: { id: 233 },
      teams: sides,
      goals: { home: 1, away: 1 },
      score: { penalty: { home: 3, away: 4 } },
    },
    {
      fixture: { id: 102, timestamp: ts, status: { short: "NS" } },
      league: { id: 39 },
      teams: sides,
    },
  ],
  "https://v3.football.api-sports.io/fixtures?ids=100": [
    {
      fixture: { id: 100, timestamp: ts - 1200, status: { short: "2H", elapsed: 63 } },
      league: { id: 233 },
      teams: sides,
      goals: { home: 2, away: 0 },
      events: [
        {
          time: { elapsed: 45, extra: 2 },
          team: { id: 1 },
          player: { id: 10, name: "P Ten" },
          assist: { id: 11, name: "P Eleven" },
          type: "Goal",
          detail: "Normal Goal",
        },
        {
          time: { elapsed: 60 },
          team: { id: 1 },
          player: { id: 12, name: "Comes On" },
          assist: { id: 10, name: "P Ten" },
          type: "subst",
          detail: "Substitution 1",
        },
        {
          time: { elapsed: 30 },
          team: { id: 2 },
          player: { id: 20, name: "Other" },
          type: "Card",
          detail: "Second Yellow card",
        },
      ],
      lineups: [
        {
          team: { id: 1 },
          formation: "4-4-2",
          startXI: [
            { player: { id: 10, name: "P Ten", number: 10, pos: "F", grid: "2:1" } },
            { player: { id: 11, name: "P Eleven", number: 1, pos: "G", grid: "1:1" } },
          ],
          substitutes: [{ player: { id: 12, name: "Comes On", number: 14, pos: "M", grid: null } }],
        },
        { team: { id: 2 }, startXI: [{ player: { id: 20, name: "Other" } }] },
      ],
      statistics: [
        {
          team: { id: 1 },
          statistics: [
            { type: "Ball Possession", value: "60%" },
            { type: "Total Shots", value: 9 },
            { type: "Offsides", value: null },
          ],
        },
        {
          team: { id: 2 },
          statistics: [
            { type: "Ball Possession", value: "40%" },
            { type: "Goalkeeper Saves", value: 4 },
          ],
        },
      ],
      players: [
        {
          team: { id: 1 },
          players: [{ player: { id: 10, photo: "https://x.example.com/10.png" } }],
        },
      ],
    },
  ],
  "https://v1.hockey.api-sports.io/games?date=2026-12-23": [
    {
      id: 200,
      timestamp: ts - 3600,
      status: { short: "P2" },
      timer: "11",
      league: { id: 35 },
      teams: sides,
      scores: { home: 2, away: 1 },
      events: true,
    },
  ],
  "https://v1.hockey.api-sports.io/games?id=200": [
    {
      id: 200,
      timestamp: ts - 3600,
      status: { short: "AOT" },
      league: { id: 35 },
      teams: sides,
      scores: { home: 3, away: 2 },
      events: true,
    },
  ],
  "https://v1.hockey.api-sports.io/games/events?game=200": [
    {
      game_id: 200,
      period: "P1",
      minute: "05",
      team: { id: 1 },
      players: ["Scorer"],
      assists: ["A", "B"],
      comment: null,
      type: "goal",
    },
    {
      game_id: 200,
      period: "P2",
      minute: 7,
      team: { id: 2 },
      players: [],
      assists: [],
      comment: "Hooking",
      type: "penalty",
    },
  ],
};
const api = createApiSportsProvider({
  getKey: () => "a-key",
  fetch: async (url) =>
    new Response(JSON.stringify({ errors: [], response: account[url] ?? [] }), { status: 200 }),
});
const ownKey = {
  answers: account,
  football: await api.fetchScoreboard("EGY", "20261223"),
  hockey: await api.fetchScoreboard("KHL", "20261223"),
  footballDetail: await api.provider.fetchSummary("EGY", "100"),
  hockeyDetail: await api.provider.fetchSummary("KHL", "200"),
};

// ------------------------------------------------------------ addons, services, circuits, dates, words

const addonModel = await at("addon-sources-model.ts");
const addon = (id, name, catalogs, extra = {}) => ({
  transportUrl: `https://${id}.example.com/cfg/manifest.json${extra.query ?? ""}`,
  manifest: { id, name, catalogs, behaviorHints: extra.hints },
});
const addons = [
  addon(
    "one",
    "Live Sports TV",
    [
      {
        type: "tv",
        id: "all",
        name: "All",
        extra: [
          { name: "genre", isRequired: true, options: ["Football", "Basketball", "All"] },
          { name: "search" },
        ],
      },
      { type: "movie", id: "m", name: "Films" },
    ],
    { query: "?t=1" },
  ),
  addon("two", "Films", [
    { type: "movie", id: "top", name: "Top" },
    { type: "channel", id: "ch", name: "Channels" },
    { type: "tv", id: "bad", name: "Needs", extra: [{ name: "code", isRequired: true }] },
  ]),
  addon("three", "Adult Sport", [{ type: "tv", id: "x", name: "X" }], { hints: { adult: true } }),
];
const metas = [
  { id: "a", type: "tv", name: "River Hawks vs Lake Bears" },
  { id: "b", name: "NBC" },
  { id: "c", type: "tv", name: "Iron Works vs Salt Flats" },
  { id: "d", type: "tv", name: "North City vs South Town", releaseDate: "2026-12-01" },
  { id: 5, name: "bad" },
  { id: "e", type: "tv", name: "Something", adult: true },
];
const addonCases = matchGames.map((game) => {
  const group = hub.hubLeague(game.league)?.group;
  const requests = addonModel.sportsAddonRequests(addons, game, group);
  return {
    game,
    group,
    urls: requests.map((r) => addonModel.sportsAddonCatalogUrl(r)),
    skip: requests[0] ? addonModel.sportsAddonCatalogUrl(requests[0], 100) : null,
    rows: addonModel
      .mergeSportsAddonListings(
        addonModel.sportsAddonListings(
          addons[0],
          addons[0].manifest.catalogs[0],
          structuredClone(metas),
          game,
        ),
      )
      .map((r) => ({ id: r.meta.id, match: r.match })),
  };
});
const { watchProviders } = await at("watch-providers.ts");
const providers = [
  ["F1", []],
  ["NBA", ["NBA TV", "ESPN"]],
  ["WNBA", ["WNBA TV"]],
  ["EPL", ["Peacock", "CNBC", "NBC"]],
  ["UFC", ["Paramount+"]],
].map(([tag, broadcasts]) => ({
  tag,
  broadcasts,
  ids: watchProviders({ ...matchGames[0], league: tag, broadcasts }).map((p) => [p.id, p.listed]),
}));
const { racingVenue } = await at("racing-venues.ts");
const { racingDefaultPhoto } = await at("racing-default-photo.ts");
const venues = [
  { league: "NASCAR", venue: "Darlington Raceway" },
  { league: "NASCAR", name: "Brickyard 400 at Indianapolis" },
  { league: "INDY", name: "Indy 500" },
  { league: "INDY", name: "Sonsio Grand Prix" },
  { league: "NASCAR", name: "Bank of America Roval 400", venue: "Charlotte" },
  { league: "NASCAR", trackId: 4 },
  { league: "NASCAR", venue: "Bristol Dirt" },
  { league: "F1", venue: "Monza" },
  { league: "INDY", venue: "Milwaukee Mile", startMs: Date.UTC(2025, 5, 1) },
  { league: "NXS", name: "The race at Talladega" },
  { league: "NASCAR", name: "Nowhere 300" },
].map((q) => ({ q, id: racingVenue(q)?.id ?? null }));
const { normalizeSportsSearch } = await at("search-text.ts");
const { isFinishedStatus, publishedDateOnly } = await at("event-status.ts");
const fieldLineups = await at("field-lineups.ts"),
  venueLineups = await at("venue-lineups.ts"),
  baseball = await at("baseball.ts"),
  { playIcon } = await at("play-icon.ts"),
  { formatStatValue } = await at("stat-format.ts");
const words = {
  search: ["São Paulo F.C.", "  Al-Hilal  ", "Bodø/Glimt", "الهلال", "A.B.C"].map((s) => ({
    s,
    out: normalizeSportsSearch(s),
  })),
  finished: ["FT", "ft ", "Final", "2H", "", "Match Finished"].map((s) => ({
    s,
    out: isFinishedStatus(s),
  })),
  dateOnly: [
    [null, "2026-12-26", "00:00:00"],
    ["2026-12-26T00:00:00", "2026-12-26", null],
    [null, "2026-12-26", "18:00:00"],
    [null, "soon", null],
  ].map(([a, b, c]) => ({ a, b, c, out: publishedDateOnly(a, b, c) ?? null })),
  photos: ["NASCAR", "INDY", "MOTOGP", "WRC", "F1", "DAKAR", "WEC", "NHRA", "MXGP"].map((l) => ({
    l,
    out: racingDefaultPhoto(l),
  })),
  icons: ["goal", "yellow_card", "red_card", "substitution", "other"].flatMap((type) =>
    [
      "",
      "Three Point Jumper made",
      "Touchdown pass",
      "Interception",
      "Home run",
      "Strikeout",
      "Foul",
      "Timeout",
    ].map((text) => ({ type, text, out: playIcon({ type, text }) })),
  ),
  stats: ["12345", "61%", "3.50", "20-40", "—"].map((v) => ({
    v,
    en: formatStatValue(v, "en"),
    de: formatStatValue(v, "de"),
  })),
};
const { searchSportsEvents } = await at("search-events.ts");
answers[`${DB}/searchevents.php?e=east%20west`] = {
  event: dbEvents.map((e) => ({
    ...e,
    idLeague: dbLeague.path,
    strLeague: dbLeague.labelEn,
    strSport: "Soccer",
  })),
};
answers[`${DB}/searchteams.php?t=east%20west`] = {
  teams: [{ idTeam: "33", strTeam: "East Westers", strBadge: "https://x.example.com/ew.png" }],
};
answers[`${DB}/eventsnext.php?id=33`] = {
  events: [
    {
      ...dbEvents[3],
      idEvent: "2001",
      idLeague: dbLeague.path,
      strLeague: dbLeague.labelEn,
      strSport: "Soccer",
    },
  ],
};
const found = await searchSportsEvents("east west", new AbortController().signal);

const squad = (list) =>
  list.map(([id, position, extra]) => ({
    id,
    name: `P ${id}`,
    jersey: id,
    position,
    starter: true,
    goals: 0,
    yellowCards: 0,
    redCards: 0,
    ...extra,
  }));
const rosters = {
  hockey: squad([
    ["1", "G"],
    ["2", "D"],
    ["3", "D"],
    ["4", "C"],
    ["5", "L"],
    ["6", "RW"],
    ["7", "C", { starter: false }],
  ]),
  rugby: squad([
    ["1", "PR"],
    ["10", "FH"],
    ["15", "FB"],
    ["22", "X"],
  ]),
  lacrosse: squad([
    ["1", "GK"],
    ["2", "D"],
    ["3", "MF"],
    ["4", "ATT"],
    ["5", "A"],
  ]),
  cricket: squad([["1", "BAT"]]),
  basketball: squad([
    ["1", "G"],
    ["2", "F"],
    ["3", "PF"],
    ["4", "C"],
    ["5", "G"],
  ]),
  baseball: squad([
    ["1", "SP", { active: false, batOrder: 9 }],
    ["2", "RP", { starter: false, active: true }],
    ["3", "CF", { active: true, batOrder: 1 }],
    ["4", "C", { batOrder: 2 }],
    ["5", "SS", { active: true, starter: false, batOrder: 3 }],
  ]),
};
const depth = {
  season: { year: 2026 },
  depthchart: [
    {
      positions: {
        qb: {
          position: { abbreviation: "QB" },
          athletes: [{ id: 12, displayName: "Thrower", jersey: "12" }],
        },
        wr1: { athletes: [] },
        zz: {},
      },
    },
    {
      positions: {
        lcb: { position: { abbreviation: "LCB" }, athletes: [{ id: "24", displayName: "Corner" }] },
      },
    },
  ],
};
const lineups = {
  football: {
    offense: fieldLineups.footballPositions("offense"),
    defense: fieldLineups.footballPositions("defense"),
  },
  depth,
  depthAnswer: fieldLineups.parseFootballDepth(depth),
  rosters,
  slots: ["hockey", "rugby", "lacrosse", "cricket"].map((sport) => ({
    sport,
    slots: venueLineups.venueLineup(sport, rosters[sport]),
  })),
  five: fieldLineups.basketballFive(rosters.basketball),
  baseball: ["pre", "in"].map((state) => ({
    state,
    defense: baseball.baseballDefense(rosters.baseball, state, state === "in" ? "2" : undefined),
    order: baseball.baseballBattingOrder(rosters.baseball, state),
  })),
};

const out = {
  now: NOW,
  zone: process.env.TZ,
  answers,
  scoreboards,
  dbEvents,
  dbCases,
  dota: dotaCases,
  soccer: { events: soccer, games: hub.parseSoccerBoard(soccer) },
  slices,
  days,
  lists,
  scopes,
  matching,
  details,
  tables,
  meetings,
  teams,
  calendars,
  ownKey,
  addons: { addons, metas, cases: addonCases },
  providers,
  venues,
  words,
  found,
  lineups,
};
writeFileSync(
  path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/sports.json"),
  `${JSON.stringify(out, null, 1)}\n`,
);
console.log(
  "sports.json",
  scoreboards.length,
  "scoreboards,",
  slices.length,
  "slices,",
  details.length,
  "matches",
);
process.exit(0);
