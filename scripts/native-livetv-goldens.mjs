// Runs the TypeScript's Live TV rules (src/lib/iptv) over playlists, guides and names written here and writes
// what they answered for the Swift port in macos/Harbor (Tests/HarborKitTests/Fixtures/livetv.json).
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-livetv-goldens.mjs
//
// The Swift tests only read the file; never edit it to make a test pass.

import { writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

process.env.TZ = "UTC";
const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const at = (p) => import(path.join(root, "src/lib/iptv", p));
const NOW = Date.UTC(2026, 11, 22, 12, 0, 0);
Date.now = () => NOW;

const m3u = await at("m3u.ts");
const { isDividerChannel } = await at("divider-filter.ts");
const { detectProviderShape } = await at("ingest/detect.ts");
const { materializePlaylistEntry } = await at("playlist-entry.ts");
const catchup = await at("catchup.ts");
const relevance = await at("group-relevance.ts");
const country = await at("country-detect.ts");
const networks = await at("top-networks.ts");
const xmltv = await at("xmltv.ts");
const resolver = await at("epg-resolver.ts");
const { setEpgOverride } = await at("epg-map.ts");
const rtl = await at("rtl.ts");
const { headersFromChannel } = await at("channel-headers.ts");
const { buildM3u, suggestExportFilename } = await at("export.ts");
const xtream = await at("xtream.ts");
const xvod = await at("xtream-vod.ts");
const classify = await at("vod-classify.ts");
const title = await at("vod-title.ts");
const { buildVodLibrary } = await at("vod.ts");
const { applyUserChannelOrder, applyUserGroupOrder } = await at("channel-order.ts");
const stats = await at("channel-stats.ts");

// ------------------------------------------------------------ playlists

const playlists = [
  `\uFEFF#EXTM3U url-tvg="guides/epg.xml, https://b.example.com/two.xml.gz" x-tvg-url='https://a.example.com/one.xml'
#EXTINF:-1 tvg-id="bbc1.uk" tvg-name="BBC One" tvg-logo="https://img.example.com/bbc1.png" group-title="UK | Entertainment",BBC One HD
http://host.example.com:8080/live/bbc1.m3u8
#EXTINF:-1 tvg-id="cnn.us" group-title="News, World" tvg-logo="https://img.example.com/a,b.png",CNN, International
#EXTVLCOPT:http-user-agent="My Agent/1.0"
#EXTVLCOPT:http-referrer=https://ref.example.com/
#EXTVLCOPT:network-caching=1000
http://host.example.com/cnn.ts
#EXTINF:3600.5 TVG-ID=plain group-title=Bare,Bare values
http://host.example.com/bare.ts|User-Agent=Agent%20Two&Referer=https%3A%2F%2Fr.example.com&Cookie=a%3Db&x=1
#EXTINF:-1,##### SPORTS #####
http://host.example.com/divider
#EXTINF:-1,-----
http://host.example.com/dashes
#EXTGRP:Sticky
#EXTINF:-1 tvg-chno="101",First sticky
http://host.example.com/s1
#EXTINF:-1 group-title="",Second sticky
#KODIPROP:inputstream.adaptive.license_type=clearkey
#KODIPROP:inputstream.adaptive.license_key=abc=def
http://host.example.com/s2

http://host.example.com/no-extinf.ts
#EXTINF:-1 tvg-name="Quoted "inner" name" group-title="A",Odd quotes
http://host.example.com/odd
#EXTINF:0 tvg-logo="",No comma name
http://host.example.com/nc
#EXTINF:-1 tvg-id="x" group-title="unclosed,Lost title
http://host.example.com/unclosed
# a comment
#EXTINF:-1 catchup="flussonic" catchup-days="7",Kanal Ärger ٣ 24
https://cdn.example.com/kanal/index.m3u8?token=abc
#EXTINF:-1 catchup="default" catchup-source="https://c.example.com/a?s=\${start}&e={utcend}&d={duration}",Catch
https://cdn.example.com/catch.m3u8
`,
  "#EXTINF:-1,Only one\r\n\r\n  http://a.example.com/1  \r\n#EXTINF:-1\r\nhttp://a.example.com/2\r#EXTINF:-1 a=1 a=2 b,Three\rhttp://a.example.com/3",
  '#EXTM3U tvg-url="file:///tmp/epg.xml"\n#EXTINF:-1 group="Second key" logo="https://l.example.com/x.png",قناة الجزيرة\nrtmp://a.example.com/live',
  "",
  "#EXTM3U\n",
];
const base = "https://host.example.com/live/playlist.m3u";
const out = {};
out.m3u = playlists.map((text) => ({
  text,
  channels: m3u.parseM3u(text, "pl-1").map((c) => ({
    ...c,
    attrs: Object.entries(c.attrs),
    headers: headersFromChannel(c) ?? {},
    decor: isDividerChannel(c.name),
  })),
  guides: m3u.readM3uHeaderEpgUrls(text, base),
  written: buildM3u(m3u.parseM3u(text, "pl-1"), 'https://e.example.com/"x".xml'),
}));
out.fileNames = ["My list!", " --ä-- ", "", "a b/c"].map((n) => [n, suggestExportFilename(n)]);
out.dividers = [
  "#### UK ####",
  "=== News ===",
  "<<< A >>>",
  "▶ Films ◀",
  "─── x ───",
  "...more...",
  "*****",
  "BBC One",
  "24/7 Friends",
  "★★★ VIP ★★★",
  "|||||a",
  "A+E",
  "¡¡¡¡Hola",
  "【】【】x",
  "a",
  "+-+-+-+",
  "ESPN+ ****",
  "Ñandú",
  "🇫🇷🇫🇷🇫🇷",
].map((n) => [n, isDividerChannel(n)]);
out.derived = [
  "http://h.example.com:80/get.php?username=a+b&password=p%26q&type=m3u_plus",
  "https://h.example.com:8443/player_api.php?username=u&password=p",
  "https://h.example.com/list.m3u?username=u&password=p",
  "not a url",
  "http://H.Example.com/get.php?username=u",
].map((u) => [u, m3u.deriveEpgUrls(u)]);

const sources = [
  { id: "a", name: "A", url: "https://h.example.com/x.m3u" },
  { id: "a", name: "A", url: "https://h.example.com/iptv/thing" },
  { id: "a", name: "A", url: "https://h.example.com" },
  { id: "a", name: "A", url: "https://h.example.com/?a=1" },
  { id: "a", name: "A", url: "https://h.example.com/playlist.m3u8" },
  { id: "a", name: "A", url: "https://h.example.com/playlists/1" },
  { id: "a", name: "A", url: "file:///etc/passwd" },
  { id: "a", name: "A", url: "javascript:alert(1)" },
  { id: "a", name: "A", url: "" },
  { id: "a", name: "A", url: " http://h.example.com:8080/get.php?username=u&password=p&type=m3u " },
  {
    id: "a",
    name: "A",
    url: "x",
    kind: "xtream",
    xtream: { server: "http://h.example.com:8080/", username: " u ", password: "p" },
  },
  {
    id: "a",
    name: "A",
    url: "x",
    kind: "xtream",
    xtream: { server: "h.example.com", username: "u", password: "p" },
  },
  { id: "a", name: "A", url: "", epgUrl: " https://e.example.com/x.xml ", kind: "epg" },
  { id: "a", name: "A", url: "", kind: "epg" },
];
out.shapes = sources.map((s) => [s, detectProviderShape(s)]);
const form = (o) => ({
  name: "N",
  kind: "m3u",
  url: "",
  epgUrl: "",
  xtream: { server: "", username: "", password: "" },
  ...o,
});
out.entries = [
  form({ url: "https://h.example.com/x.m3u" }),
  form({ url: "https://h.example.com/x.m3u", epgUrl: "https://h.example.com/e.xml" }),
  form({ kind: "epg", epgUrl: "https://h.example.com/e.xml" }),
  form({
    kind: "xtream",
    xtream: { server: "http://h.example.com:8080//", username: "a b", password: "p&q/ü!" },
  }),
].map((f) => [f, materializePlaylistEntry("pl-9", f)]);

// ------------------------------------------------------------ catch-up

const ch = (o) => ({
  id: "s::x::0",
  tvgId: null,
  name: "X",
  logo: null,
  group: null,
  url: "http://h.example.com/a.ts",
  catchupSource: null,
  durationSec: null,
  attrs: {},
  ...o,
});
const start = Date.UTC(2026, 11, 22, 3, 4, 5),
  end = start + 95 * 60_000 + 30_000;
out.catchup = [
  ch({}),
  ch({ url: "http://h.example.com:8080/live/us%20er/pa/123.ts" }),
  ch({ url: "http://h.example.com/user/pass/77.m3u8?x=1" }),
  ch({ url: "http://h.example.com/user/pass/77.m3u8", attrs: { catchup: "xc" } }),
  ch({ attrs: { catchup: "xtream" } }),
  ch({ url: "https://f.example.com/ch/index.m3u8?token=1", attrs: { catchup: "flussonic" } }),
  ch({ url: "https://f.example.com/ch/mpegts", attrs: { "catchup-type": "fs" } }),
  ch({ url: "https://f.example.com/ch/mono.m3u8", attrs: { catchup: "FS" } }),
  ch({ url: "https://f.example.com/ch/video.mpd", attrs: { catchup: "flussonic" } }),
  ch({
    attrs: { catchup: "append" },
    catchupSource: "?utc={utc}&end=${end}&o={offset}&m={duration-minutes}&z={unknown}",
  }),
  ch({
    url: "http://h.example.com/a.ts?t=1",
    attrs: { catchup: "append" },
    catchupSource: "utc=${start}",
  }),
  ch({
    attrs: { catchup: "default" },
    catchupSource:
      "https://c.example.com/${start:Y-m-d}/{utc:H-M-S}/{Start}.ts?n={now}&l=${lutc}&d=${dur}",
  }),
  ch({ attrs: { catchup: "shift" } }),
  ch({ url: "http://h.example.com/a.ts?t=1", attrs: { catchup: "timeshift" } }),
  ch({ catchupSource: "append" }),
  ch({ attrs: { catchup: "weird" } }),
].map((c) => [
  { ...c, attrs: Object.entries(c.attrs) },
  catchup.detectCatchupType(c),
  catchup.buildCatchupUrl(c, start, end, NOW),
  catchup.buildCatchupUrl(c, start, start + 1000, NOW),
]);
out.catchupTimes = { start, end, now: NOW };

// ------------------------------------------------------------ groups, countries, networks

const groups = [
  "UK | Sports",
  "US | NEWS",
  "USA Entertainment",
  "FR: Cinéma",
  "🇩🇪 Germany",
  "🇫🇷 France TV",
  "Sports",
  "news",
  "Kids",
  "Zebra",
  "AR | قنوات",
  "ARG Futbol",
  "EX-YU",
  "ex yu",
  "Latino",
  "UK",
  "[UK] Kids",
  "Movies",
  "ESP - Deportes",
  "Türkiye",
  "24/7 Shows",
  "PT/BR",
  "IN | HINDI",
  "documentary",
  "|UK| Music",
  "UK: ",
  "(US) Local",
  "English Movies",
  "NORDIC > SE",
  "- - -",
  "éclair",
  "Eclair",
  "eclipse",
  "a",
  "B",
  "Été",
  "_under",
  "1st",
  "10th",
  "2nd",
];
out.groups = groups.map((g) => [
  g,
  relevance.scoreGroupForUser(g, "GB", ["French", "German"]),
  relevance.scoreGroupForUser(g, "US", ["English"]),
  country.detectCountryFromGroup(g)?.code ?? null,
  country.stripCountryPrefix(g),
]);
out.sortedGroups = [
  ["GB", ["French", "German"]],
  ["US", ["English"]],
  ["BR", ["Portuguese", "Spanish"]],
].map(([r, l]) => [r, l, relevance.sortGroupsByRelevance(groups, r, l)]);
const named = (n, g, i, attrs = {}) => ch({ id: `s::${n}::${i}`, name: n, group: g, attrs });
const channels = [
  ["US: ABC (WABC) New York", "US | LOCAL"],
  ["ABC HD", "US | ENTERTAINMENT"],
  ["ABC Family", "US | ENTERTAINMENT"],
  ["ABC News Live", "US | NEWS"],
  ["CBS National", "US | LOCAL"],
  ["CBS Sports HQ", "US | SPORTS"],
  ["NBC LA West", "US | LOCAL"],
  ["CNN HD backup", "US | NEWS"],
  ["CNN", "US | NEWS"],
  ["CNN Brasil", "BR | NEWS"],
  ["ESPN", "US | SPORTS"],
  ["ESPN2 HD", "US | SPORTS"],
  ["ESPN stream 2", "US | SPORTS"],
  ["Globo SP", "BR | ABERTOS"],
  ["GloboNews", "BR | NEWS"],
  ["SporTV 2", "BR | ESPORTES"],
  ["BBC One HD", "UK | ENTERTAINMENT"],
  ["BBC One", "UK | ENTERTAINMENT"],
  ["Sky Sports F1", "UK | SPORTS"],
  ["A&E", "US | ENTERTAINMENT"],
  ["E! HD", "US | ENTERTAINMENT"],
  ["HBO Max", "US | MOVIES"],
  ["HBO 2 East", "US | MOVIES"],
  ["Nothing", null],
  ["Canal", "FR | CINEMA"],
  ["Track", "Music"],
].map(([n, g], i) => named(n, g, i, i === 25 ? { "tvg-country": "se;no" } : {}));
const slim = (c) => ({
  id: c.id,
  name: c.name,
  group: c.group,
  url: c.url,
  attrs: Object.entries(c.attrs),
});
out.channels = channels.map(slim);
out.sortedChannels = relevance
  .sortChannelsByGroupRelevance(channels, "US", ["English"])
  .map((c) => c.id);
out.networks = ["US", "BR", "UK", "DE"].map((r) => {
  const rows = networks.rowsForRegion(r);
  const inRegion = networks.filterChannelsByRegion(channels, r);
  return [
    r,
    rows.map((x) => [x.id, x.title, x.networks.length]),
    inRegion.map((c) => c.id),
    networks
      .resolveNetworks(
        inRegion,
        rows.flatMap((x) => x.networks),
      )
      .map((n) => [n.def.id, n.channel.id]),
    networks.promoteTopChannelsToFront(channels, rows, inRegion).map((c) => c.id),
  ];
});
const byCountry = country.indexChannelsByCountry(channels);
out.countries = byCountry.countries.map((c) => [
  c.code,
  c.name,
  c.short,
  c.count,
  byCountry.channelsByCountry.get(c.code).map((x) => x.id),
]);
for (const [i, n] of [
  [3, 4],
  [8, 3],
  [10, 2],
  [12, 9],
])
  for (let k = 0; k < n; k++) stats.recordChannelPlay(channels[i]);
out.userOrder = applyUserChannelOrder(channels, [
  channels[5].id,
  "gone",
  channels[1].id,
  channels[3].id,
]).map((c) => c.id);
out.userGroups = applyUserGroupOrder(["a", "b", "c", "d"], {
  pinned: ["d", "x", "b"],
  hidden: ["c"],
});
out.arabic = [
  ["قناة الجَزيرة الإخبارية", "الجزيره"],
  ["Al Jazeera", "jaz"],
  ["beIN ٣", "3"],
  ["مـصـر", "مصر"],
  ["BBC", "ة"],
  ["ÇA VA", "ça"],
].map(([h, n]) => [h, n, rtl.arabicAwareMatch(h, n), rtl.normalizeArabic(h)]);

// ------------------------------------------------------------ the guide

const guide = `<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE tv SYSTEM "xmltv.dtd"><tv>
<channel id="bbc1.uk"><display-name lang="en">BBC One</display-name><display-name>1</display-name><icon src="https://img.example.com/b.png" /></channel>
<channel id="SkySportsNews.uk"><display-name><![CDATA[Sky Sports News & More]]></display-name></channel>
<channel id="jaz"><display-name>الجزيرة</display-name></channel>
<channel id="empty.one"></channel>
<channel id="dup"><display-name>One</display-name></channel><channel id="dup"></channel>
<programme start="20261222110000 +0000" stop="20261222120000 +0000" channel="bbc1.uk"><title lang="en">News &amp; Weather</title><desc>It&#39;s &lt;b&gt;on&lt;/b&gt; &#x1F600; &amp;lt;</desc><category lang="en">News</category><icon src="https://img.example.com/n.png"/></programme>
<programme channel="bbc1.uk" stop="20261222150000 +0100" start="20261222130000 +0100"><title><![CDATA[Film <Late>]]></title></programme>
<programme start="20261222140000" stop="20261222150000" channel="bbc1.uk"><title></title><desc>  </desc></programme>
<programme start="20261222143000 +0000" stop="20261222144500 +0000" channel="bbc1.uk"><title>Overlaps</title></programme>
<programme start="20261222120000 -0330" stop="20261222110000 -0330" channel="bbc1.uk"><title>Backwards</title></programme>
<programme start="2026122212" stop="20261222110000" channel="bbc1.uk"><title>Bad time</title></programme>
<programme pdc-start="20201222140000" start="20261222120000 +0000" stop="20261222123000 +0000" channel="SkySportsNews.uk"><title>Half
 time</title></programme>
<programme start="20261222123000 +0000" stop="20261222130000 +0000" channel="SkySportsNews.uk"><title>Second half</title></programme>
<programme start="20261222110000 +0000" stop="20261222130000 +0000" channel="jaz"><title>أخبار</title></programme>
<programme start="20261222110000 +0000" stop="20261222130000 +0000" channel="NoMeta HD"><title>Named by id</title></programme>
</tv>`;
const parsed = xmltv.parseXmltv(guide);
out.guide = {
  text: guide,
  channels: [...parsed.channelMeta].map(([k, v]) => [k, v.displayName, v.icon]),
  programmes: parsed.programs,
};
out.times = [
  "20261222180000 +0530",
  "20261222180000",
  "20261222180000 -0800",
  "20261222180000+0100",
  "20261322180000 +0000",
  "20260230000000 +0000",
  "20261222180000 +01",
  "2026",
  "20260010120000",
  " 20261222180000",
  "20240229235960 +0000",
  "19700101000000",
].map((s) => [s, Number.isNaN(xmltv.parseXmltvTime(s)) ? null : xmltv.parseXmltvTime(s)]);
const index = {
  byChannel: xmltv.indexProgramsByChannel(parsed.programs),
  channelMeta: parsed.channelMeta,
  fetchedAt: NOW,
};
const wants = [
  ch({ id: "a", tvgId: "bbc1.uk", name: "BBC One" }),
  ch({ id: "b", tvgId: "bbc1.uk", name: "Something", attrs: { "tvg-shift": "+1.5" } }),
  ch({ id: "c", tvgId: "nope", name: "B.B.C One!" }),
  ch({ id: "d", tvgId: null, name: "الجَزيره" }),
  ch({ id: "e", tvgId: "SkySportsNews.uk", name: "UK: Sky Sports News HD" }),
  ch({ id: "f", tvgId: "SkySportsNews.uk", name: "SkySportsNews" }),
  ch({ id: "g", tvgId: "SkySportsNews.uk", name: "Sky Cinema" }),
  ch({ id: "h", tvgId: null, name: "NoMeta HD" }),
  ch({ id: "i", tvgId: null, name: "ab" }),
  ch({ id: "j", tvgId: "bbc1.uk", name: "Picked by hand" }),
  ch({ id: "k", tvgId: null, name: "Picked, gone" }),
  ch({ id: "l", tvgId: "jaz", name: "J", attrs: { "tvg-shift": "x" } }),
];
setEpgOverride("j", "jaz");
setEpgOverride("k", "not there");
const counts = resolver.computeTvgIdCounts(wants);
out.matched = [0, -2.5].map((h) => [
  h,
  wants.map((c) => {
    const p = resolver.epgProgramsForChannel(c, index, counts, h) ?? [];
    const on = xmltv.findCurrent(p, NOW);
    return [
      { ...c, attrs: Object.entries(c.attrs) },
      p.map((x) => [x.title, x.startMs, x.endMs]),
      on.current?.title ?? null,
      on.next?.title ?? null,
    ];
  }),
]);

// ------------------------------------------------------------ Xtream

const b64 = (s) => Buffer.from(s).toString("base64");
const answers = {
  "": {
    user_info: { auth: 1, status: "Active", allowed_output_formats: ["m3u8", "RTMP"] },
    server_info: { server_protocol: "https", https_port: "8443", port: "80" },
  },
  get_live_categories: [
    { category_id: "1", category_name: "UK | Sports" },
    { category_id: 2, category_name: "News" },
    null,
    {},
  ],
  get_live_streams: [
    {
      num: 1,
      name: 'Sky ["One"], {x}',
      stream_id: 11,
      stream_icon: " https://i.example.com/1.png ",
      epg_channel_id: "sky.uk",
      category_id: "1",
      tv_archive: 1,
      tv_archive_duration: "7",
    },
    {
      name: b64("Канал Один"),
      stream_id: "12",
      stream_icon: "",
      epg_channel_id: null,
      category_id: "9",
      tv_archive: "0",
    },
    { name: "ESPN", stream_id: 13, category_id: 2 },
    { name: "", stream_id: 14 },
    { name: "No id" },
    null,
    { name: "Test1234", stream_id: 15, tv_archive: 1, tv_archive_duration: "x" },
  ],
  get_short_epg: {
    epg_listings: [
      {
        title: b64("Later"),
        description: "",
        start_timestamp: "1797944400",
        stop_timestamp: 1797948000,
      },
      {
        title: b64("Now ü"),
        description: b64("What it is"),
        start_timestamp: 1797940800,
        stop_timestamp: "1797944400",
      },
      { title: "x", start_timestamp: 5, stop_timestamp: 5 },
    ],
  },
  get_vod_categories: [{ category_id: "5", category_name: "Films" }],
  get_vod_streams: [
    {
      stream_id: 1,
      name: "EN - The Film (2020) 1080p",
      stream_type: "movie",
      stream_icon: "https://i.example.com/f.png",
      category_id: "5",
      container_extension: "mkv",
    },
    { stream_id: 2, name: "Live one", stream_type: "live" },
    { stream_id: 3, name: "Bare" },
  ],
  get_series_categories: [],
  get_series: [
    { series_id: 7, name: "The Show", cover: "https://i.example.com/s.png" },
    { series_id: 8, name: "Film", stream_type: "movie" },
  ],
  get_series_info: {
    episodes: {
      2: [
        {
          id: 201,
          episode_num: "1",
          title: "Second",
          container_extension: "mp4",
          season: 2,
          info: { movie_image: "https://i.example.com/e.png", duration_secs: "1500", plot: " P " },
        },
      ],
      1: [
        { id: "101", episode_num: 2, title: "B" },
        { id: 100, episode_num: 1, title: "A", info: {} },
        {},
      ],
    },
  },
};
const asked = [];
globalThis.fetch = async (url) => {
  asked.push(String(url));
  return new Response(JSON.stringify(answers[new URL(url).searchParams.get("action") ?? ""]));
};
const creds = xtream.credsFromServer("http://H.example.com:8080/x/", "us er", "p&ss/ü");
const caps = await xtream.fetchXtreamUserInfo(creds);
const full = (c) => ({ ...c, attrs: Object.entries(c.attrs) });
const live = await xtream.fetchXtreamLiveChannels(creds, "pl-1", "ts", caps);
const films = await xvod.fetchXtreamVod(creds, "pl-1");
const series = await xvod.fetchXtreamSeries(creds, "pl-1");
out.xtream = {
  creds,
  answers,
  asked,
  live: live.map(full),
  films: films.map(full),
  series: series.map(full),
  short: await xtream.fetchXtreamShortEpg(creds, "11"),
  episodes: (
    await xvod.fetchXtreamSeriesEpisodes(creds, "pl-1", {
      series_id: 7,
      name: "The Show",
      cover: "https://i.example.com/s.png",
    })
  ).map(full),
};
out.base64 = [
  "ESPN",
  "Test1234",
  "SGVsbG8=",
  "SGVsbG8",
  "QkJDIE9uZQ==",
  "",
  "  VFYx ",
  "AAAA",
  "Zm9v/w==",
  "Discovery",
].map((s) => [s, xtream.decodeBase64(s)]);

// ------------------------------------------------------------ films and series

const names = [
  "AR-MA - Title of It",
  "AR - EN - Another One",
  "4K-OSN+ | الدم المشروك S01E02",
  "The Movie (2019) [1080p] WEB-DL",
  "Show.Name.S02E05.720p.HDTV",
  "Show Name 3x07",
  "Breaking Bad - Pilot",
  "Series Episode 4",
  "US|VIP - Something 2021",
  "🇫🇷 | Le Film 1999",
  "S01 E01",
  "2012",
  "Part 2",
  "Name Pt. 3",
  "Movie: The Sequel",
  "HD",
  "EN - The Film (2020) 1080p",
  "x - y - z",
  "Dark S1 E3 - Past and Present",
  "24 S01E01",
  "1917 (2019)",
];
out.titles = names.map((n) => [
  n,
  title.cleanTitle(n),
  title.extractYear(n),
  title.parseSeriesEpisode(n),
  title.showTitleFromEpisode(n),
]);
const vod = [
  ["http://h/movie/a/b/1.mkv", "VOD", "The Movie (2019) HD"],
  ["http://h/movie/a/b/2.mkv", "VOD", "The Movie (2019) 4K"],
  ["http://h/series/a/b/3.mkv", "x", "Show S01E02"],
  ["http://h/series/a/b/4.mkv", "x", "Show S01E01"],
  ["http://h/series/a/b/5.mkv", "x", "show s02e01"],
  ["http://h/live/a/b/6.ts", "Series", "Show S01E09"],
  ["http://h/a/7.ts", "Movies", "HBO"],
  ["http://h/a/8.mp4", "", "Loose file"],
  ["http://h/a/9.mp4", "TV Shows", "Loose show"],
  ["http://h/a/10", "Films", "Grouped"],
  ["http://h/a/11", "Séries", "Accent"],
  ["http://h/a/12", "News", "CNN"],
  ["http://h/a/13.mkv", "Movies", "Film S01E01"],
  ["http://h/a/14", "News", "Morning S02E03"],
  ["http://h/a/15.m3u8", "Peliculas", "X"],
  ["http://h/a/17.mp4", "Series", "Loose show"],
  ["http://h/a/16.mp4", "Series", "Loose show"],
]
  .map(([url, group, name], i) => ch({ id: `pl-1::${i}`, url, group, name }))
  .concat([
    ch({ id: "pl-1::t", name: "Typed", attrs: { "tvg-type": "Movie" } }),
    ch({ id: "pl-1::u", name: "Typed S3E4", attrs: { type: "series" } }),
    ch({
      id: "pl-1::v",
      url: "",
      name: "The Show",
      attrs: { "tvg-type": "series", "xtream-series-id": "7" },
    }),
  ]);
out.vod = {
  channels: vod.map((c) => [full(c), classify.classifyChannel(c), classify.isLiveChannel(c)]),
  library: buildVodLibrary([{ id: "pl-1", name: "P", channels: vod }], new Map()),
};

writeFileSync(
  path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/livetv.json"),
  JSON.stringify(out, null, 1) + "\n",
);
