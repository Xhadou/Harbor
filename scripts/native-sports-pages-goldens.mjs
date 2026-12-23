// The second half of the Sports goldens: the parsers behind an event's, a team's and somebody's page, and esports and
// NASCAR's own feeds, over answers written here (macos/Harbor/Tests/HarborKitTests/Fixtures/sports-pages.json).
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-sports-pages-goldens.mjs
//
// The Swift tests only read the file; never edit it to make a test pass.

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

process.env.TZ = "America/New_York";
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
await import(path.join(root, "tests/_localstorage-stub.ts"));
const at = (p) => import(path.join(root, "src/lib/sports", p));
const NOW = Date.UTC(2026, 11, 23, 20, 0, 0),
  H = 3_600_000;
Date.now = () => NOW;
const iso = (h) => new Date(NOW + h * H).toISOString();
const maybe = (f) => {
  try {
    return f();
  } catch {
    return null;
  }
};

// ------------------------------------------------------------ esports

const feeds = await at("esports-feeds.ts"),
  bo3api = await at("esports-bo3-api.ts"),
  rails = await at("esports-match-rail.ts"),
  dotaTv = await at("esports-dota-broadcasts.ts");
const row = (m) => [
  m.game,
  m.id,
  { upcoming: "pre", live: "in", recent: "post" }[m.state],
  m.startMs,
  m.event.id,
  m.event.name,
  m.event.logo ?? null,
  m.event.stage || null,
  m.teams.map((t) => [
    t.id,
    t.name,
    t.code || null,
    t.logo ?? null,
    t.score ?? null,
    t.winner ?? null,
  ]),
  m.bestOf ?? null,
  (m.streams ?? []).map((s) => [s.title, s.url, s.platform]),
  m.sourceUrl,
];
const sec = (h) => Math.floor((NOW + h * H) / 1000);
const dota = {
  done: [
    {
      match_id: 1,
      start_time: sec(-2),
      radiant_name: "Red",
      dire_name: "Blue",
      radiant_team_id: 5,
      dire_team_id: 6,
      radiant_score: 30,
      dire_score: 22,
      radiant_win: true,
      league_name: "Big Cup",
      leagueid: 9,
    },
    {
      match_id: 2,
      start_time: sec(-60),
      radiant_name: "Red",
      dire_name: "Blue",
      radiant_team_id: 5,
      dire_team_id: 6,
      leagueid: 9,
    },
    { match_id: 3, start_time: sec(-5), radiant_name: null, dire_name: "Blue", leagueid: 9 },
    { match_id: 4, start_time: sec(-5), radiant_name: "A", dire_name: "B", leagueid: 0 },
    {
      match_id: 5,
      start_time: sec(-6),
      radiant_name: "A",
      dire_name: "B",
      radiant_team_id: 7,
      dire_team_id: 8,
      radiant_score: 1,
      dire_score: 0,
      radiant_win: false,
      leagueid: 10,
    },
  ],
  live: [
    {
      match_id: 6,
      activate_time: sec(-0.3),
      team_name_radiant: "Red",
      team_name_dire: "Blue",
      team_id_radiant: 5,
      team_id_dire: 6,
      radiant_score: 4,
      dire_score: 9,
      league_id: 9,
      last_update_time: sec(-0.01),
    },
    {
      match_id: 7,
      activate_time: sec(-0.3),
      team_name_radiant: "Old",
      team_name_dire: "News",
      league_id: 9,
      last_update_time: sec(-1),
    },
    {
      match_id: 8,
      activate_time: sec(-0.3),
      team_name_radiant: "No",
      team_name_dire: "Clock",
      league_id: 9,
    },
  ],
};
const side = (id, name) => ({ id, name, image_url: `https://files.example.com/${id}.png` });
const bo3Row = (id, status, h, extra = {}) => ({
  id,
  slug: `match-${id}`,
  status,
  discipline_id: 1,
  start_date: iso(h),
  bo_type: 3,
  team1_id: 1,
  team2_id: 2,
  team1: side(1, "Tide"),
  team2: side(2, "Keel"),
  team1_score: 1,
  team2_score: 0,
  tournament: {
    id: 40,
    name: "Harbor Masters",
    slug: "harbor-masters",
    image_url: "https://files.example.com/t.png",
  },
  stage: { title: "Harbor Masters Playoffs" },
  round: { name: "Semi-final" },
  streams: [],
  ...extra,
});
const bo3 = {
  next: {
    total: { count: 5 },
    links: { self: "/matches?filter%5Bmatches.discipline_id%5D%5Beq%5D=1" },
    results: [
      bo3Row(1, "current", -1, {
        streams: [
          {
            name: "Second",
            platform: 2,
            raw_url: "https://www.youtube.com/@harbor",
            viewers_number: 9,
          },
          { platform: 1, raw_url: "https://www.twitch.tv/harbor", official: true },
          { platform: 1, raw_url: "https://evil.example.com/x" },
          { name: "Shut", platform: 3, raw_url: "https://kick.com/shut", blocked: true },
        ],
      }),
      bo3Row(2, "upcoming", 5),
      bo3Row(3, "upcoming", 24 * 40),
      bo3Row(4, "defwin", 1),
      bo3Row(5, "upcoming", 3, { team2: null, team2_id: null }),
    ],
  },
  done: {
    total: { count: 900 },
    results: [bo3Row(9, "finished", -4, { winner_team_id: 1, team1_score: 2 })],
  },
  wrong: { total: { count: 1 }, results: [bo3Row(1, "current", -1, { discipline_id: 4 })] },
  none: { results: [] },
};
const bo3Case = (raw, statuses) =>
  maybe(() =>
    feeds
      .allowedEsportsStreams(
        bo3api.bo3FeedMatches(bo3api.parseBo3Matches(raw, { game: "cs2", statuses }, NOW)),
      )
      .map(row),
  );
const riotEvent = (id, state, h, extra = {}) => ({
  __typename: "EventMatch",
  id,
  startTime: iso(h),
  state,
  blockName: "Week 2",
  league: { id: "98", name: "LCK", image: "http://static.lolesports.com/lck.png" },
  tournament: { id: "111", name: 'Winter "A" {1}' },
  matchTeams: [
    {
      id: "lol:team:1",
      name: "Tide",
      code: "TID",
      image: "https://am.example.com/1.png",
      result: { gameWins: 1, outcome: null },
    },
    {
      id: "2",
      name: "Keel",
      code: "KEL",
      image: null,
      result: { gameWins: 0, outcome: state === "completed" ? "win" : null },
    },
  ],
  match: { strategy: { type: "bestOf", count: 5 } },
  streams: [
    { provider: "twitch", parameter: "lck", locale: "en-US" },
    { provider: "youtube", parameter: "abcdefghijk", name: "Main" },
    { provider: "afreeca", parameter: "x" },
  ],
  ...extra,
});
const riotPage = `<html><script>self.x=[${[riotEvent("1", "inProgress", -1), riotEvent("2", "unstarted", 9), riotEvent("3", "completed", -7), riotEvent("x4", "unstarted", 9), riotEvent("5", "unstarted", 9, { tournament: {}, matchTeams: [] }), riotEvent("6", "unstarted", 11, { tournament: null, match: null })].map((e) => JSON.stringify(e)).join(",")},{"__typename":"EventMatch","broken]</script></html>`;
const uid = (n) => `0000000${n}-1111-2222-3333-444444444444`;
/** What the page's own packing makes of an object: every value once, keys by number. */
const packed = (value) => {
  const table = [];
  const add = (v) => {
    const i = table.push(null) - 1;
    table[i] = Array.isArray(v)
      ? v.map(add)
      : v && typeof v === "object"
        ? Object.fromEntries(Object.entries(v).map(([k, x]) => [`_${add(k)}`, add(x)]))
        : v;
    return i;
  };
  add(value);
  return `window.__reactRouterContext.streamController.enqueue(${JSON.stringify(JSON.stringify(table))});`;
};
const blastMatch = (n, extra) => ({
  id: uid(n),
  type: "BO5",
  scheduledAt: iso(6),
  teamA: { id: uid(7), name: "Tide", shortName: "TID" },
  teamB: { id: "keel", name: "Keel", shortName: "KEL" },
  teamAScore: 2,
  teamBScore: 1,
  stageName: "Finals",
  name: "Match " + n,
  metadata: {},
  ...extra,
});
const blastPage = `<script>${packed({
  data: {
    tournaments: [
      {
        id: "winter-major",
        name: "Winter Major",
        matches: [
          blastMatch(1, {}),
          blastMatch(2, {
            startedAt: iso(-1),
            metadata: { externalStreamUrl: "https://www.twitch.tv/rocketleague" },
          }),
          blastMatch(3, { startedAt: iso(-9), hasFinished: true, type: "x" }),
          { ...blastMatch(4, {}), teamB: {} },
          { id: "short" },
        ],
      },
      { id: "Bad Id", name: "x", matches: [] },
    ],
  },
})}</script>`;
const parsed = {
  dota2: [
    ...feeds.parseOpenDotaEsports(dota.done, false, NOW),
    ...feeds.parseOpenDotaEsports(dota.live, true, NOW),
  ],
  cs2: bo3api.bo3FeedMatches(
    bo3api.parseBo3Matches(bo3.next, { game: "cs2", statuses: ["current", "upcoming"] }, NOW),
  ),
  lol: feeds.parseRiotEsports(riotPage, "lol", NOW),
  rocketleague: feeds.parseBlastRocketLeague(blastPage, NOW),
};
const board = (keys) =>
  rails
    .esportsRailMatches(
      rails.selectedEsportsFeeds(
        Object.entries(parsed).map(([game, matches]) => ({
          game,
          matches,
          fetchedAt: NOW,
          status: "ready",
        })),
        keys,
      ),
      NOW,
    )
    .map((m) => `${m.game}:${m.id}`);
const leagueData = {
  info: { league_id: 9 },
  streams: [
    { stream_url: "https://www.twitch.tv/harbor", name: "Main", language: 0 },
    { stream_url: "https://evil.example.com" },
    { stream_url: "https://www.youtube.com/watch?v=abcdefghijk", name: "" },
  ],
};
async function teamsAndCups() {
  const ranks = await at("esports-rankings.ts"),
    people = await at("esports-profiles.ts"),
    { esportsTeamDirectory } = await at("esports-team-directory.ts"),
    { esportsTeamLeague } = await at("esports-team-identity.ts");
  const series = await at("esports-series.ts"),
    model = await import(path.join(root, "src/views/sports/esports-event-model.ts"));
  const on = "2026-12-21",
    rank = (id, name, place, extra = {}) => ({
      rank: place,
      score: 1000.5 - place * 100,
      rank_diff: 1,
      ranking_date: on,
      team_id: id,
      team: { id, name, slug: name.toLowerCase(), image_url: `https://files.bo3.gg/${id}.png` },
      roster_players: [
        {
          id: 70 + place,
          nickname: `p${place}`,
          slug: `p-${place}`,
          image_url: "https://other.example.com/x.png",
        },
        { id: 0, nickname: "none" },
        { id: 5, nickname: "" },
      ],
      ...extra,
    });
  const table = (meta, data) => ({
    meta: {
      discipline_id: 1,
      region: "worldwide",
      ranking_date: on,
      is_official: true,
      updated_at: iso(-30),
      ...meta,
    },
    data,
  });
  const rankings = {
    good: table({}, [
      rank(2, "Keel", 2, { rank_diff: "-3" }),
      rank(1, "Tide", 1),
      rank(3, "Buoy", 3, {
        score: -4,
        rank_diff: 1.5,
        team: { id: 3, name: "Buoy", slug: "../x", image_url: "http://files.bo3.gg/3.png" },
      }),
      rank(2, "Keel again", 5),
      rank(4, "Old", 4, { ranking_date: "2026-12-14" }),
      rank(5, "Other", 5, { team_id: 6 }),
      rank(6, "", 6),
      rank(7, "Far", 101),
      rank("x", "Id", 7),
      rank(8, "Text", "8"),
    ]),
    old: table({ ranking_date: "2026-11-30", is_official: "true" }, [
      rank(1, "Tide", 1, { ranking_date: "2026-11-30" }),
    ]),
    dota: table({ discipline_id: 4 }, [rank(1, "Tide", 1)]),
    region: table({ region: "europe" }, [rank(1, "Tide", 1)]),
    date: table({ ranking_date: "2026-02-31" }, [
      rank(1, "Tide", 1, { ranking_date: "2026-02-31" }),
    ]),
    later: table({ ranking_date: "2026-12-26" }, [
      rank(1, "Tide", 1, { ranking_date: "2026-12-26" }),
    ]),
    empty: table({}, []),
  };
  const ranked = (r) =>
    maybe(() => {
      const a = ranks.parseEsportsRankings(r, NOW);
      return {
        asOf: a.asOf,
        official: a.isOfficial,
        stale: a.stale,
        teams: a.teams.map((t) => [
          t.id,
          t.name,
          t.rank,
          t.points ?? null,
          t.rankChange ?? null,
          t.logo || null,
          t.url ?? null,
          t.players.map((p) => [p.id, p.name, p.image ?? null, p.url ?? null]),
        ]),
      };
    });
  const rated = [
    {
      team_id: 11,
      name: "Low",
      tag: "LOW",
      rating: 900.4,
      wins: 3,
      losses: 9,
      last_match_time: sec(-24),
      logo_url: "https://cdn.example.com/11.png",
    },
    {
      team_id: 12,
      name: "High",
      tag: "HI",
      rating: 1500,
      wins: 30,
      losses: 5,
      last_match_time: sec(-48),
      logo_url: "http://cdn.example.com/12.png",
    },
    { team_id: 13, name: "Gone", rating: 1600, last_match_time: sec(-24 * 100) },
    { team_id: 14, name: "Never" },
    { team_id: 15, name: "", last_match_time: sec(-1) },
    { team_id: 1, name: "No rating", last_match_time: sec(-1), logo_url: null },
  ];
  // The same names among the tournaments as a year of them has.
  const names = [
    ["IEM Krakow 2027", "cs2"],
    ["Intel Extreme Masters XXV", "cs2"],
    ["ESL Pro League Season 23", "cs2"],
    ["PGL Major Singapore 2026", "cs2"],
    ["PGL Major RMR Qualifier", "cs2"],
    ["Esports World Cup 2026: Playoffs", "dota2"],
    ["EWC Riyadh", "lol"],
    ["The International 2026", "dota2"],
    ["TI15", "dota2"],
    ["TI 15 Qualifier", "dota2"],
    ["Tie Breaker League", "dota2"],
    ["Dream League S27", "dota2"],
    ["DreamLeague Division 2", "dota2"],
    ["BLAST Slam VI", "dota2"],
    ["BLAST Slam VI", "cs2"],
    ["LCK · Rounds 1-2", "lol"],
    ["LCK Challengers", "lol"],
    ["LCK Academy Series", "lol"],
    ["LEC Wïnter", "lol"],
    ["Worlds", "lol"],
    ["World Championship 2026", "lol"],
    ["Mid-Season Invitational", "lol"],
    ["VCT Americas Stage 1", "valorant"],
    ["VALORANT Champions 2026", "valorant"],
    ["Champions Tour EMEA", "valorant"],
    ["VCT Masters Santiago", "valorant"],
    ["Game Changers Champions", "valorant"],
    ["RLCS 2027 Paris Major", "rocketleague"],
    ["RLCS World Championship", "rocketleague"],
    ["Rocket League Championship Series", "rocketleague"],
    ["Major League Rocket League", "rocketleague"],
    ["Ｍajor Open", "cs2"],
    ["Harbor Cup", "cs2"],
    ["Major Harbor Cup", null],
    ["", "cs2"],
  ];
  const cup = (id, name, extra) => ({
    tournament: {
      id,
      name,
      slug: `cup-${id}`,
      image_url: `https://files.bo3.gg/t${id}.png`,
      ...extra,
    },
  });
  const cups = {
    total: { count: 9 },
    results: [
      bo3Row(
        21,
        "current",
        -1,
        cup(50, "IEM Krakow 2027", {
          tier: "s",
          event_level: "major",
          prize: 1_250_000,
          start_date: iso(-30),
          end_date: iso(200),
        }),
      ),
      bo3Row(
        22,
        "upcoming",
        4,
        cup(50, "IEM Krakow 2027", {
          tier: "s",
          event_level: "major",
          prize: 1_250_000,
          start_date: iso(-30),
          end_date: iso(200),
        }),
      ),
      bo3Row(23, "upcoming", 30, cup(51, "Nobody's Cup", { tier: "S", prize: 0 })),
      bo3Row(24, "upcoming", 31, cup(52, "Small Cup", { tier: "c", prize: 5000 })),
      bo3Row(
        25,
        "upcoming",
        60,
        cup(53, "PGL Harbor", { tier: "a", event_level: "LAN 2!", start_date: iso(24 * 20) }),
      ),
      bo3Row(
        26,
        "upcoming",
        61,
        cup(54, "ESL One  Tide", {
          event_level: "major",
          slug: "Not A Slug",
          image_url: "http://x.example.com/y.png",
        }),
      ),
      bo3Row(
        27,
        "upcoming",
        62,
        cup(55, "BLAST Premier Ended", { start_date: iso(-24 * 9), end_date: iso(-24 * 3) }),
      ),
      bo3Row(28, "upcoming", 63, {
        ...cup(56, "ESL ONE TIDE", {}),
        team1: side(3, "Buoy"),
        team1_id: 3,
      }),
    ],
  };
  const query = { game: "cs2", statuses: ["current", "upcoming"] },
    page = bo3api.parseBo3Matches(cups, query, NOW),
    all = { ...parsed, cs2: bo3api.bo3FeedMatches(page) };
  const sums = model.esportsEventSummaries(
      Object.entries(all).map(([game, matches]) => ({
        game,
        matches,
        fetchedAt: NOW,
        status: "ready",
      })),
      page.tournaments,
    ),
    order = series.rankEsportsEvents(sums, { now: NOW });
  const first = ranks.parseEsportsRankings(rankings.good, NOW).teams;
  return {
    rankings,
    ranked: Object.fromEntries(Object.entries(rankings).map(([k, r]) => [k, ranked(r)])),
    rated,
    ratedOut: people
      .parseEsportsTeams(rated, NOW)
      .map((t) => [
        String(t.id),
        t.name,
        t.tag,
        t.logo || null,
        t.rating ?? null,
        t.wins ?? null,
        t.losses ?? null,
      ]),
    directory: esportsTeamDirectory(Object.values(all).flat(), first).map((t) => [
      t.game,
      t.id,
      t.name,
      t.logo ?? null,
      t.ranking?.rank ?? null,
      t.matches.map((m) => m.id),
    ]),
    teamLeagues: [
      ["lol", ["LCK · Week 2"]],
      ["lol", ["LCK", "lec"]],
      ["lol", ["MSI"]],
      ["rocketleague", ["Rlcs Open"]],
      ["rocketleague", ["Winter Major"]],
      ["cs2", ["RLCS"]],
    ].map(([game, events]) => ({
      game,
      events,
      league:
        esportsTeamLeague(
          game,
          events.map((name) => ({ game, event: { name } })),
        ) ?? null,
    })),
    seriesNames: names.map(([name, game]) => [
      name,
      game,
      series.normalizeSeriesName(name),
      series.matchEsportsSeries(name, game ?? undefined)?.name ?? null,
      series.isMajorEventName(name),
    ]),
    cups,
    cupSums: sums.map((c) => [
      c.id,
      c.name,
      c.eventIds,
      c.logo ?? null,
      c.teams.map((t) => t.name),
      c.matchCount,
      c.liveCount,
      c.status,
      c.startMs ?? null,
      c.endMs ?? null,
      c.prize?.totalUsd ?? null,
      c.sourceUrl ?? null,
    ]),
    cupOrder: order.map((e) => [
      e.event.id,
      e.series?.name ?? null,
      e.tierChip ?? (e.event.level === "major" ? "Major" : null),
      e.weight,
      e.score,
    ]),
  };
}
const esports = {
  dota,
  dotaDone: feeds.parseOpenDotaEsports(dota.done, false, NOW).map(row),
  dotaLive: feeds.parseOpenDotaEsports(dota.live, true, NOW).map(row),
  bo3,
  bo3Next: bo3Case(bo3.next, ["current", "upcoming"]),
  bo3Done: bo3Case(bo3.done, ["finished"]),
  bo3Wrong: bo3Case(bo3.wrong, ["current", "upcoming"]),
  bo3None: bo3Case(bo3.none, ["finished"]),
  bo3Urls: [
    ["cs2", ["current", "upcoming"], 1],
    ["dota2", ["upcoming"], 4],
  ].map(([game, statuses]) => ({
    game,
    statuses,
    url: bo3api.bo3MatchesUrl({ game, statuses, limit: 100 }),
  })),
  riotPage,
  riot: feeds.parseRiotEsports(riotPage, "lol", NOW).map(row),
  riotNone: maybe(() => feeds.parseRiotEsports("<html></html>", "lol", NOW)),
  blastPage,
  blast: feeds.parseBlastRocketLeague(blastPage, NOW).map(row),
  blastNone: maybe(() => feeds.parseBlastRocketLeague("<html></html>", NOW)),
  allowed: feeds.allowedEsportsStreams(parsed.cs2).map(row),
  rails: [null, ["EPL"], ["DOTA2", "LCK"], ["LEC", "RLCS"], ["CS2"]].map((keys) => ({
    keys,
    games: keys && rails.esportsRailGames(keys),
    ids: board(keys ?? undefined),
  })),
  ...(await teamsAndCups()),
  leagueData,
  broadcasts: dotaTv.parseDotaLeagueBroadcasts(leagueData).map((s) => [s.title, s.url, s.platform]),
};

// ------------------------------------------------------------ NASCAR

const nascar = await at("nascar-data.ts");
const race = {
  race_id: 5625,
  series_id: 1,
  race_season: 2026,
  race_name: "Harbor 300",
  track_name: "World Wide Technology Raceway",
  track_id: 45,
  date_scheduled: "2026-09-13T15:00:00",
  scheduled_laps: 240,
  actual_laps: 247,
  scheduled_distance: 300,
  inspection_complete: true,
  stage_1_laps: 45,
  stage_2_laps: 140,
  schedule: [
    { run_type: 1, event_name: "Practice", start_time_utc: "2026-09-12T19:00:00" },
    { run_type: 3, event_name: "Race", start_time_utc: "2026-09-13T19:00:00" },
  ],
};
const who = (id, name, extra = {}) => ({
  Nascar_Driver_ID: id,
  Full_Name: name,
  Driver_Series: "nascar-cup-series",
  Team: "Tide Racing",
  Badge: String(id % 100),
  Image_Small: `https://www.nascar.com/${id}.png`,
  Driver_Page: `https://www.nascar.com/drivers/d-${id}`,
  DOB: "1992-07-31T00:00:00",
  Hometown_City: "Harbor",
  Hometown_State: "CA",
  Crew_Chief: "Cliff",
  ...extra,
});
const directory = {
  response: [
    who(4030, "Kyle One"),
    who(4031, "Lee Two", {
      Image_Small: "https://other.example.com/x.png",
      Firesuit_Image: "javascript:x",
    }),
    who(4032, "", {}),
    who(4033, "Sam Three", { Driver_Series: "nascar-oreilly-auto-parts-series" }),
  ],
};
const points = [
  {
    driver_id: 4031,
    driver_name: "Lee Two",
    position: 2,
    points: 2159,
    starts: 28,
    wins: 1,
    poles: 0,
    top_5: 11,
    top_10: 15,
    laps_led: 838,
    dnf: 3,
    car_no: "31",
    manufacturer: "Ford",
  },
  {
    driver_id: 4030,
    driver_name: "Kyle One",
    position: 1,
    points: 2200,
    playoff_points: 12,
    starts: 28,
    wins: 4,
    delta_leader: 0,
  },
  { driver_id: 4050, driver_name: "New Face", position: 0, points: 3 },
];
const finish = (id, name, pos, extra = {}) => ({
  race_id: 5625,
  series_id: 1,
  driver_id: id,
  driver_fullname: name,
  team_name: "Tide",
  car_number: String(id % 100),
  car_make: "Ford",
  finishing_position: pos,
  starting_position: pos + 1,
  laps_completed: 247,
  laps_led: 80,
  points_earned: 40 - pos,
  finishing_status: "Running",
  diff_laps: 0,
  diff_time: pos > 1 ? 1.25 : 0,
  qualifying_speed: 180.5,
  ...extra,
});
const weekend = {
  weekend_race: [
    {
      ...race,
      results: [
        finish(4031, "Lee Two", 2),
        finish(4030, "Kyle One", 1),
        finish(4033, "Sam Three", 3, { diff_laps: 2 }),
      ],
    },
  ],
  weekend_runs: [],
};
const raceGame = (
  state,
  name = "NASCAR Cup Series at World Wide Technology Raceway",
  extra = {},
) => ({
  id: "1",
  league: "NASCAR",
  state,
  startMs: Date.parse("2026-09-13T19:00:00Z"),
  detail: "",
  home: { id: "", name, abbr: "", logo: "", score: "", winner: false },
  away: { id: "", name: "", abbr: "", logo: "", score: "", winner: false },
  context: { id: "1", name, venue: "", round: "", draw: "", major: false },
  ...extra,
});
const running = {
  race_id: 5625,
  series_id: 1,
  run_type: 3,
  lap_number: 100,
  laps_in_race: 240,
  flag_state: 1,
  vehicles: [
    {
      driver: { driver_id: 4030, full_name: "Kyle One (C)" },
      vehicle_number: "30",
      vehicle_manufacturer: "Ford",
      running_position: 7,
      starting_position: 2,
      laps_completed: 100,
      laps_led: [{ start_lap: 80, end_lap: 84 }],
      last_lap_speed: 171.2,
      delta: 3.5,
    },
  ],
};
const table = nascar.parseNascarDrivers(directory, 1),
  other = { ...race, race_id: 5626, race_name: "Another 300" },
  unfinished = { ...race, inspection_complete: false };
const figures = (s) =>
  [s.starts, s.wins, s.poles, s.top5, s.top10, s.lapsLed, s.dnf].map((x) => x ?? null);
const result = (r) => [
  r.driver.id,
  r.driver.name,
  r.driver.carNumber ?? null,
  r.driver.team ?? null,
  r.driver.manufacturer ?? null,
  r.driver.image ?? null,
  r.position ?? null,
  r.grid ?? null,
  r.laps ?? null,
  r.lapsLed ?? null,
  r.status ?? null,
  r.points ?? null,
  r.speed ?? null,
];
const raceRow = (r) => [
  r.raceId,
  r.name,
  r.trackName,
  r.trackId ?? null,
  r.startMs,
  r.scheduledLaps ?? null,
  r.completedLaps ?? null,
  r.state,
  r.partial,
  r.results.map(result),
  r.sessions.map((s) => [s.name, s.startMs, s.type]),
];
const racing = {
  race,
  other,
  directory,
  points,
  weekend,
  running,
  unfinished,
  games: {
    over: raceGame("post"),
    live: raceGame("in"),
    named: raceGame("post", "Harbor 300"),
    late: { ...raceGame("post"), startMs: raceGame("post").startMs + 7 * 24 * H },
  },
  drivers: [1, 2].map((n) =>
    nascar
      .parseNascarDrivers(directory, n)
      .map((d) => [
        d.id,
        d.name,
        d.image ?? null,
        d.carNumber ?? null,
        d.team ?? null,
        d.url ?? null,
        d.hometown ?? null,
        d.crewChief ?? null,
      ]),
  ),
  standings: nascar
    .parseNascarStandings(points, table)
    .map((s) => [
      s.driver.id,
      s.driver.name,
      s.position ?? null,
      s.points ?? null,
      s.playoffPoints ?? null,
      figures(s),
    ]),
  starts: [
    race,
    { date_scheduled: "2026-09-13T15:00:00" },
    { date_scheduled: "2026-02-15T15:00:00" },
    { race_date: "2026-02-15T15:00:00Z" },
  ].map((r) => ({ row: r, ms: nascar.nascarRaceStart(r) })),
  matched: [
    ["over", [race]],
    ["over", [race, other]],
    ["named", [race, other]],
    ["late", [race]],
  ].map(([g, rows]) => ({
    game: g,
    rows: rows.map((r) => r.race_id),
    id:
      nascar.matchNascarRace(
        {
          over: raceGame("post"),
          named: raceGame("post", "Harbor 300"),
          late: { ...raceGame("post"), startMs: raceGame("post").startMs + 7 * 24 * H },
        }[g],
        { series_1: rows },
      )?.race_id ?? null,
  })),
  over: raceRow(nascar.parseNascarRace(raceGame("post"), race, weekend, table)),
  on: raceRow(
    nascar.parseNascarRace(
      raceGame("in"),
      unfinished,
      { weekend_race: [{ ...unfinished, results: weekend.weekend_race[0].results }] },
      table,
      running,
    ),
  ),
  bare: raceRow(nascar.parseNascarRace(raceGame("pre"), unfinished, null, [])),
};

// ------------------------------------------------------------ pages: a competition, a team, a market, a record

const hub = await at("hub-data.ts"),
  comp = await at("competition-metadata.ts"),
  club = await at("team-profile.ts"),
  odds = await at("market-odds.ts"),
  { boxingRecord } = await at("boxing-record.ts"),
  videos = await at("athlete-videos.ts");
const golf = hub.HUB_LEAGUES.find((l) => l.group === "golf" && !/^\d+$/.test(l.path));
const golfer = (id, order, score, extra = {}) => ({
  id: String(id),
  order,
  score,
  athlete: { displayName: `Golfer ${id}`, headshot: { href: `https://a.espncdn.com/${id}.png` } },
  status: { position: { displayName: `T${order}` }, displayValue: "F" },
  ...extra,
});
const golfGame = {
  id: "800",
  eventId: "800",
  league: golf.tag,
  source: "espn",
  state: "in",
  startMs: NOW - 9 * H,
  detail: "R2",
  home: { id: "", name: "Links Classic", abbr: "", logo: "", score: "", winner: false },
  away: { id: "", name: "", abbr: "", logo: "", score: "", winner: false },
  context: {
    id: "800",
    name: "Links Classic",
    venue: "Old Links",
    round: "",
    draw: "",
    major: false,
  },
};
const golfAnswer = {
  events: [
    {
      id: "800",
      name: "Links Classic",
      date: iso(-9),
      competitions: [
        {
          id: "80",
          date: iso(-9),
          status: { type: { state: "in", description: "In progress", shortDetail: "Round 2" } },
          competitors: [
            golfer(1, 1, "-9"),
            golfer(2, 2, { displayValue: "-7" }),
            golfer(3, 3, null, { athlete: {} }),
          ],
        },
      ],
    },
  ],
};
const entrants = (l) => l.map((e) => [e.position ?? null, e.name, e.team ?? null, e.result ?? ""]);
const resultText = [
  "2\tBen Okafor\tKeel\t+1.4\n1\t/Ada Moreno/Hana Mori\tTide\t3:36.02\nDNF\tCarl Dent\t-",
  "1\tAda Moreno\t9\r\n1\tAgain\t8\n500\tFar\t1",
  "Ada won it.",
  null,
];
const roster = {
  athletes: [
    {
      position: "Goalkeepers",
      items: [
        {
          id: "1",
          fullName: "Ada Moreno",
          jersey: "1",
          position: { displayName: "Goalkeeper" },
          headshot: { href: "https://a.espncdn.com/1.png" },
        },
      ],
    },
    { id: "2", displayName: "Ben Okafor", position: { abbreviation: "MF" } },
    { displayName: "" },
  ],
};
const stats = {
  results: {
    stats: {
      categories: [
        {
          displayName: "General",
          stats: [
            { name: "gamesPlayed", displayName: "Games", displayValue: "17" },
            { name: "x", displayName: "", displayValue: "1" },
          ],
        },
        { stats: [{ displayName: "Goals", value: 31, displayValue: "31" }] },
      ],
    },
  },
};
const fixtures = {
  events: [
    {
      id: "1",
      name: "A at B",
      date: iso(-50),
      competitions: [
        {
          status: { type: { state: "post", shortDetail: "FT", description: "Full Time" } },
          competitors: [
            {
              id: "10",
              homeAway: "home",
              score: { displayValue: "2" },
              winner: true,
              team: { id: "10", displayName: "A" },
            },
            {
              id: "11",
              homeAway: "away",
              score: { displayValue: "1" },
              team: { id: "11", displayName: "B" },
            },
          ],
        },
      ],
    },
    {
      id: "2",
      name: "Not theirs",
      competitions: [{ competitors: [{ id: "5", team: { id: "5" } }] }],
    },
  ],
};
const oddsGame = {
  id: "1",
  league: "NBA",
  state: "pre",
  startMs: NOW + H,
  detail: "",
  home: { id: "1", name: "River Hawks", abbr: "", logo: "", score: "", winner: false },
  away: { id: "2", name: "Lake Béars", abbr: "", logo: "", score: "", winner: false },
};
const market = (extra) => ({
  slug: "a-b",
  question: "River Hawks vs Lake Bears",
  sportsMarketType: "moneyline",
  gameStartTime: iso(1),
  outcomes: '["River Hawks","Lake Bears"]',
  outcomePrices: '["0.61","0.4"]',
  ...extra,
});
const markets = {
  events: [
    {
      slug: "e",
      title: "Lake Bears at River Hawks",
      markets: [
        market({}),
        market({ closed: true }),
        market({ sportsMarketType: "spreads" }),
        market({ outcomePrices: '["0.9","0.9"]' }),
        market({ gameStartTime: iso(20) }),
        market({ slug: "bad slug" }),
        market({
          outcomes: ["River Hawks", "Draw", "Lake Bears"],
          outcomePrices: ["0.3", "0.3", "0.4"],
          slug: "three",
        }),
      ],
    },
    { title: "Else" },
  ],
};
const pages = {
  golf: {
    league: golf.key,
    game: golfGame,
    answer: golfAnswer,
    out: (() => {
      const c = comp.parseEspnCompetition(golfGame, golfAnswer);
      return {
        entrants: entrants(c.entrants),
        sessions: (c.sessions ?? []).map((s) => [s.name, s.startMs, s.status ?? ""]),
      };
    })(),
  },
  text: resultText.map((s) => ({ s, out: entrants(comp.parseCompetitionResultText(s)) })),
  roster: {
    raw: roster,
    out: club
      .parseEspnTeamRoster(roster)
      .map((p) => [p.id ?? null, p.name, p.position ?? null, p.jersey ?? null]),
  },
  stats: { raw: stats, out: club.parseEspnTeamStats(stats).map((s) => [s.label, s.value]) },
  events: {
    raw: fixtures,
    team: "10",
    out: club
      .parseEspnTeamEvents(fixtures, "10")
      .map((e) => [e.name, e.status ?? null, e.score ?? null]),
  },
  odds: {
    raw: markets,
    game: oddsGame,
    out: odds
      .parseMarketOdds(markets, oddsGame)
      .map((m) => [m.question, m.url, m.outcomes.map((o) => [o.name, o.probability])]),
  },
  records: [
    "W 20 · L 1 · D 0 · KO 15",
    "W 20 · L 1",
    "20-1-0",
    "W 1 · W 2 · L 1 · D 0",
    undefined,
  ].map((s) => ({ s: s ?? null, out: boxingRecord(s)?.map((r) => r.value) ?? null })),
  search: [
    ["Ada Moreno", "UFC"],
    ["Søren Å", "NBA"],
    ["Bo", "ATP"],
  ].map(([name, league]) => ({ name, league, url: videos.athleteYoutubeSearch(name, league) })),
};

writeFileSync(
  path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/sports-pages.json"),
  `${JSON.stringify({ now: NOW, zone: process.env.TZ, esports, racing, pages }, null, 1)}\n`,
);
console.log(
  "sports-pages.json",
  Object.values(parsed).flat().length,
  "esports matches,",
  racing.standings.length,
  "drivers",
);
process.exit(0);
