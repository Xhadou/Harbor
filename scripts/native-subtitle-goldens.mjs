// Records what the released app's subtitle code does with a set of inputs, for the Swift port in
// macos/Harbor (Tests/HarborKitTests/Fixtures/subtitles-*.json).
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-subtitle-goldens.mjs
//
// The Swift tests only read these files; never edit one to make a test pass. No network: every
// provider is answered from ANSWERS below.

import { mkdirSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const OUT = path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures");
const load = (p) => import(pathToFileURL(path.join(root, "src/lib/subtitles", p)).href);
const write = (name, value) => {
  mkdirSync(OUT, { recursive: true });
  writeFileSync(path.join(OUT, name), JSON.stringify(value) + "\n");
};

// A small repeatable random source, so a run gives the same cases every time.
export function random(seed) {
  let a = seed >>> 0;
  return () => {
    a = (a + 0x6d2b79f5) >>> 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const lang = await load("language.ts");
const parser = await load("parser.ts");
const serialize = await load("serialize.ts");
const encoding = await load("encoding.ts");
const address = await load("provider-url.ts");
const search = await load("search.ts");
const prepare = await load("prepare.ts");
const contract = await load("autosync/sub-source-contract.ts");
const subdl = await load("autosync/sub-source-subdl.ts");
const subsource = await load("autosync/sub-source-subsource.ts");
const sources = await load("autosync/sub-sources.ts");
const wyzie = await load("providers/wyzie.ts");
const os3 = await load("providers/opensubtitles-v3.ts");
const classify = await load("provider-classification.ts");
const label = await load("provider-label.ts");
// Addresses under strem.io ask the page where it is served from; node has no page.
globalThis.window ??= { location: { hostname: "app.invalid" } };

// --- Words, addresses, files ---------------------------------------------------------------------

const LANGS = [
  "en",
  "eng",
  "English",
  "EN",
  "en-US",
  "pt-BR",
  "pt_BR",
  "pob",
  "Portuguese (Brazil)",
  "português (brasil)",
  "es-MX",
  "es-419",
  "spa-AR",
  "es-ES",
  "Latino",
  "zh-Hans",
  "zht",
  "chi",
  "Mandarin",
  "العربية",
  "русский",
  "francais",
  "Français",
  "türkçe",
  "turkce",
  "tiếng việt",
  "tieng viet",
  "in",
  "iw",
  "xx",
  "",
  "  de ",
  "Klingon",
  "unknown",
  "cze",
  "sr-Latn",
  "por-br",
  "Make Hindi",
  "hin",
  "日本語",
  "jp",
  "nob",
  "nl_BE",
  "und",
];
const words = {
  normalize: LANGS.map((l) => [
    l,
    lang.normalizeLang(l),
    lang.languageName(l),
    lang.isKnownLanguage(l),
    lang.isPlausibleLang(l),
    lang.isGeneratedLangLabel(l),
  ]),
  offers: [
    "Make Spanish (Latin America) (SPN)",
    "make x",
    "make",
    "SubMaker Notice",
    "error: failed",
    "a".repeat(30),
    "Make " + "a".repeat(70),
    "timed out",
  ].map((l) => [l, lang.isPlausibleLang(l), lang.isGeneratedLangLabel(l)]),
  score: [
    ["en", ["English"]],
    ["en", []],
    ["pt-br", ["pt", "en"]],
    ["pt", ["pt-br", "en"]],
    ["es-419", ["es", "es-MX"]],
    ["fr", ["en", "de"]],
    ["de", ["en", "de", "fr"]],
  ].map(([l, p]) => [l, p, lang.langScore(l, p)]),
  addresses: [
    "https://a.example/x.srt",
    "http://a.example/x",
    "ftp://a.example/x",
    "https://localhost/x",
    "https://foo.local/x",
    "http://127.0.0.1:1/x",
    "http://10.1.2.3/x",
    "http://172.16.0.1/x",
    "http://172.32.0.1/x",
    "http://192.168.1.1/",
    "http://192.0.2.1/",
    "http://198.18.0.1/",
    "http://198.51.100.7/",
    "http://203.0.113.9/",
    "http://100.64.0.1/",
    "http://100.128.0.1/",
    "http://169.254.1.1/",
    "http://8.8.8.8/x",
    "http://[::1]/x",
    "http://[2001:4860:4860::8888]/x",
    "http://[2001:db8::1]/x",
    "http://[2002:808:808::]/x",
    "http://[fe80::1]/x",
    "http://[::ffff:8.8.8.8]/x",
    "http://[::ffff:10.0.0.1]/x",
    "https://u:p@a.example/x",
    "https://router.lan/x",
    "nonsense",
    "",
    "https://a.internal./x",
    "https://x.home.arpa/x",
  ].map((u) => [u, address.isSafeProviderSubtitleUrl(u)]),
  local: [
    ["http://127.0.0.1:7000/s.srt", "http://localhost:7000"],
    ["http://127.0.0.1:7001/s.srt", "http://localhost:7000"],
    ["http://192.168.1.4:7000/s", "http://192.168.1.4:7000"],
    ["http://192.168.1.5:7000/s", "http://192.168.1.4:7000"],
    ["https://a.example/s", "https://a.example"],
    ["http://[::1]:7000/s", "http://127.0.0.1:7000"],
    ["https://127.0.0.1:7000/s", "http://127.0.0.1:7000"],
  ].map(([u, b]) => [u, b, address.isLocalAddonSubtitleUrl(u, b)]),
  classify: [
    [{ hi: "1", forced: 0 }, ["x"]],
    [{}, ["Film.2019.SDH.srt"]],
    [{}, ["Film.Forced.srt"]],
    [{ sdh: "maybe", hearingImpaired: null }, ["closed captions"]],
    [{ foreign_parts: true }, []],
    [{}, ["Foreign Parts Only"]],
    [{ ai_translated: "yes" }, []],
    [{}, ["Film [AI-translated]"]],
    [{ hearing_impaired: false }, ["Film SDH"]],
  ].map(([m, l]) => [m, l, classify.classifyProviderSubtitleMetadata(m, l)]),
  upstream: [
    "Sub DL",
    "https://subdl.com/x",
    "SubSource",
    "subsource.strem.top",
    "resubdlx",
    "OpenSub",
    "sub_source v2",
  ].map((w) => [w, label.inferSubtitleUpstreamProvider(w) ?? null]),
  fps: [
    [23.976, null],
    ["25", null],
    [5, "Film 24 fps"],
    [null, "Film.23.976fps"],
    [null, "Film 1080p"],
    [null, "x 9fps"],
  ].map(([v, l]) => [v, l, label.subtitleFpsFromMetadata(v, l) ?? null]),
};

const FILES = {
  srt: "1\r\n00:00:01,000 --> 00:00:02,500\r\n<i>Hello</i> &amp; {\\an8}bye\\Nnow\r\n\r\n2\n00:00:05,5 --> 00:00:07,25\nTwo\nlines\n\n\n3\n00:00:03.100 --> 00:00:04.000\nEarlier\n\nbad block\n\n4\n00:00:09,000 --> 00:00:10,000\n",
  bom: "\ufeff1\n01:02:03,004 --> 01:02:05,006\nWith a mark\n",
  vtt: "WEBVTT - title\n\nNOTE nothing\n\nintro\n00:01.000 --> 00:02.000 align:start\nOne\n\n01:00:03.500 --> 01:00:04.750\n<c.yellow>Two</c>\n",
  ass: "[Script Info]\nTitle: x\n\n[V4+ Styles]\nFormat: Name\n\n[Events]\nFormat: Layer, Start, End, Style, Name, MarginL, MarginR, MarginV, Effect, Text\nDialogue: 0,0:00:05.10,0:00:06.55,Default,,0,0,0,,{\\i1}Hello, you\\Nthere{\\i0}\nDialogue: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,First\\hone\nComment: 0,0:00:01.00,0:00:02.00,Default,,0,0,0,,No\nDialogue: 0,bad,0:00:02.00,Default,,0,0,0,,No\n",
  empty: "",
  plain: "just words\n\nand more words",
};
words.files = Object.values(FILES).map((t) => {
  const cues = parser.parseSubtitle(t);
  return [t, cues, serialize.toSrt(cues), serialize.toVtt(cues)];
});

const ARABIC =
  "1\n00:00:01,000 --> 00:00:02,000\nمرحبا بالعالم هذا هو الفيلم الذي كان في السلام\n\n2\n00:00:03,000 --> 00:00:04,000\nلا أنا من هنا\n";
const LATIN =
  "1\n00:00:01,000 --> 00:00:02,000\nÇa va très bien, déjà vu – l’été\n\n2\n00:00:03,000 --> 00:00:04,000\nNoël à la plage\n";
const single = (text, label) => {
  const map = new Map();
  const d = new TextDecoder(label);
  for (let i = 255; i >= 0; i--) map.set(d.decode(new Uint8Array([i])), i);
  return Uint8Array.from([...text].map((c) => map.get(c) ?? 63));
};
const utf16 = (t, big) =>
  Uint8Array.from([
    ...(big ? [0xfe, 0xff] : [0xff, 0xfe]),
    ...[...t].flatMap((c) => {
      const u = c.charCodeAt(0);
      return big ? [u >> 8, u & 255] : [u & 255, u >> 8];
    }),
  ]);
const BYTES = [
  [new TextEncoder().encode(ARABIC), {}],
  [single(ARABIC, "windows-1256"), { lang: "ar" }],
  [single(ARABIC, "windows-1256"), {}],
  [single(ARABIC, "iso-8859-6"), { lang: "ar" }],
  [single(LATIN, "windows-1252"), {}],
  [single(LATIN, "windows-1252"), { lang: "fr" }],
  [single(LATIN, "windows-1252"), { lang: "fr", encoding: "cp1252" }],
  [single(ARABIC, "windows-1256"), { lang: "ar", encoding: "windows-1256" }],
  [utf16(LATIN, false), {}],
  [utf16(LATIN, true), { lang: "fr" }],
  [new TextEncoder().encode("\ufeff" + LATIN), { lang: "fr" }],
  [Uint8Array.from([0x81, 0x90, 1, 2, 3, 0xff]), {}],
  [new Uint8Array(0), {}],
  [single(LATIN, "windows-1252"), { encoding: "made-up" }],
  [new TextEncoder().encode(LATIN), { encoding: "latin1", lang: "ar" }],
];
words.encoding = BYTES.map(([b, o]) => {
  const r = encoding.decodeSubtitleBytesDetailed(b, o);
  return [
    Buffer.from(b).toString("base64"),
    o.encoding ?? null,
    o.lang ?? null,
    r.text,
    r.encoding,
    r.healthScore,
    r.healthy,
  ];
});

const cuesText = (n) =>
  Array.from(
    { length: n },
    (_, i) => `${i + 1}\n00:00:0${i + 1},000 --> 00:00:0${i + 1},900\nLine ${i + 1}\n`,
  ).join("\n");
words.prepare = [];
for (const [name, text, hints] of [
  ["x.srt", cuesText(3), {}],
  ["x", cuesText(3), {}],
  ["x.vtt", FILES.vtt, {}],
  ["x.ass", FILES.ass, {}],
  ["x.srt", cuesText(1), {}],
  ["x.txt", "no subtitle here", {}],
  ["x.srt", cuesText(3), { durationSec: 1 }],
  ["x.srt", "1\n00:00:01,000 --> 00:05:00,000\nLong\n\n2\n00:06:00,000 --> 00:06:01,000\nx\n", {}],
]) {
  let out;
  try {
    const r = await prepare.prepareSubtitleBytes(name, new TextEncoder().encode(text), hints, {
      createPlayable: async () => ({ url: "x", cleanup() {} }),
    });
    out = { format: r.format, cues: r.cues.length };
  } catch (e) {
    out = { error: e.reason };
  }
  words.prepare.push([name, text, hints.durationSec ?? null, out]);
}
write("subtitles-words.json", words);

// --- Providers -----------------------------------------------------------------------------------

const movie = {
  type: "movie",
  imdbId: "tt1234567",
  title: "The Film",
  year: 2019,
  langs: ["English", "pt-br"],
  filename: "/a/The.Film.2019.1080p.BluRay.x264-SPARKS.mkv",
};
const episode = {
  type: "series",
  imdbId: "tt0903747",
  title: "The Show",
  season: 1,
  episode: 2,
  langs: ["en"],
  filename: "The.Show.S01E02.1080p.WEB-DL.mkv",
};

const subdlMovie = {
  status: true,
  results: [{ imdb_id: "tt1234567", tmdb_id: 55 }],
  subtitles: [
    {
      release_name: "The.Film.2019.1080p.BluRay.x264-SPARKS",
      name: "SUBDL.zip",
      lang: "english",
      language: "EN",
      url: "/subtitle/1-2.zip",
      hi: false,
      downloads: 120,
      author: "anna",
      rating: { good: 9, bad: 1 },
      framerate: 2,
      quality: "bluray",
      production_type: 0,
      trusted: 1,
      size: "1234",
    },
    {
      releases: ["The.Film.WEB-DL", "The.Film.WEBRip"],
      name: "b.srt",
      lang: "pt",
      language: "BR",
      url: "https://dl.subdl.com/subtitle/3.srt",
      hi: 1,
      production_type: 3,
      match_score: 92,
      match_confidence: "HIGH",
      match_type: "filename",
      match_reasons: ["name"],
      degraded: false,
    },
    { name: "no address", language: "EN" },
    { name: "odd", language: "EN", url: "ftp://x.example/a", downloads: null },
  ],
};
const subdlShow = {
  status: true,
  results: [{ imdb_id: "tt0903747" }],
  subtitles: [
    {
      release_name: "The.Show.S01.WEB-DL",
      language: "EN",
      url: "/subtitle/pack.zip",
      season: 1,
      full_season: true,
      unpack_files: [
        {
          file_n_id: 11,
          name: "The.Show.S01E01.srt",
          season: 1,
          episode: 1,
          url: "/file/11.srt",
          language: "EN",
        },
        {
          file_n_id: 12,
          name: "The.Show.S01E02.srt",
          season: 1,
          episode: 2,
          url: "/file/12.srt",
          language: "EN",
          format: "srt",
          hi: 0,
          md5: "abc",
          size: 900,
        },
      ],
    },
    {
      release_name: "The.Show.S01.BluRay",
      language: "EN",
      url: "/subtitle/pack2.zip",
      season: 1,
      full_season: 1,
      uploaded_at: "2020-01-02",
      rating: 4.5,
    },
  ],
};
const subsourceTitles = {
  success: true,
  data: [
    { movieId: 7, title: "The Film", type: "movie", releaseYear: 2019, imdbId: "tt1234567" },
    {
      movieId: 8,
      title: "The Show",
      type: "series",
      releaseYear: 2008,
      imdbId: "tt0903747",
      season: 1,
    },
    {
      movieId: 5,
      title: "The  Film!",
      alternateTitle: "Le Film",
      type: "movie",
      releaseYear: 2019,
    },
  ],
};
const subsourceRows = {
  success: true,
  data: [
    {
      subtitleId: 100,
      language: "english",
      releaseInfo: ["The.Film.2019.1080p.BluRay.x264-SPARKS", "The.Film.BluRay"],
      hearingImpaired: false,
      foreignParts: false,
      framerate: "23.976",
      productionType: "retail",
      releaseType: "BluRay",
      downloads: 40,
      rating: { good: 3, bad: 0 },
      contributors: [{ displayname: "bob" }, { displayname: "eve" }],
      createdAt: "2021-01-01T00:00:00Z",
      size: 50000,
    },
    {
      subtitleId: 101,
      language: "brazilian_portuguese",
      releaseInfo: "The.Film.WEB",
      hearingImpaired: true,
      productionType: "machine",
      uploaderId: 9,
    },
    { subtitleId: 102, language: "english", productionType: "Forced", downloads: 0 },
    { language: "english" },
  ],
};
const gestShows = { shows: [{ id: "show-1" }] };
const gestSubs = {
  matchingSubtitles: [
    {
      subtitleId: "g1",
      version: "WEB-DL.x264",
      language: "English",
      downloadUri: "/subtitles/download/g1",
      completed: true,
      hearingImpaired: true,
    },
    { subtitleId: "g2", completed: false, downloadUri: "/x" },
  ],
};
const podRows = {
  data: [
    {
      id: "p1",
      language: "en",
      hearing_impaired: true,
      fps: 23.976,
      releases: ["The.Film.2019.BluRay"],
      download: "/subtitles/p1/download",
    },
    { id: "p2", language: "de", foreign: true, url: "/subtitles/p2" },
    { language: "en", releases: ["x.y"] },
  ],
};
const wyzieRows = [
  {
    id: 1,
    url: "https://w.example/1.srt",
    display: "English",
    language: "en",
    format: "SRT",
    encoding: "UTF-8",
    isHearingImpaired: true,
    release: "The.Film.2019.WEB-DL",
    downloads: 4,
  },
  {
    url: "https://w.example/2.srt",
    display: "Portuguese (Brazil)",
    language: "zz",
    hi: false,
    uploader: "u",
  },
  { id: 3, display: "none" },
];
const osRows = {
  subtitles: [
    {
      id: "1",
      url: "https://subs5.strem.io/en/1",
      lang: "eng",
      m: "The.Film.2019.1080p.BluRay.x264-SPARKS",
      SubFormat: "srt",
    },
    { id: "2", url: "https://subs5.strem.io/en/2", lang: "eng", m: "The.Film.HDCAM.SDH" },
    { id: "2", url: "https://subs5.strem.io/en/2", lang: "eng" },
    { id: "3", url: "https://subs5.strem.io/pt/3", lang: "pob" },
  ],
};

let asked = [];
const bodies = [];
const answer = (q) => async (url) => {
  const u = new URL(String(url));
  const show = q === episode;
  const body =
    u.host === "api.subdl.com"
      ? show
        ? subdlShow
        : subdlMovie
      : u.host === "api.subsource.net"
        ? u.pathname.endsWith("/movies/search")
          ? subsourceTitles
          : subsourceRows
        : u.host === "api.gestdown.info"
          ? u.pathname.startsWith("/shows")
            ? gestShows
            : gestSubs
          : u.host === "www.podnapisi.net"
            ? podRows
            : u.host === "sub.wyzie.io"
              ? wyzieRows
              : osRows;
  if (!bodies.includes(body)) bodies.push(body);
  asked.push([
    String(url)
      .replace(/([?&])api_key=[^&]*&?/, "$1")
      .replace(/[?&]$/, ""),
    bodies.indexOf(body),
  ]);
  return new Response(JSON.stringify(body), {
    status: 200,
    headers: { "content-type": "application/json" },
  });
};
const ctx = {
  userAgent: "Harbor",
  subdlApiKey: "KEY",
  subsourceApiKey: "KEY",
  netAllowed: true,
  bypassCache: true,
};
const clean = (list) => list.map((r) => JSON.parse(JSON.stringify(r)));

const providers = [];
const everything = {};
for (const [name, q] of [
  ["movie", movie],
  ["episode", episode],
  ["byTitle", { ...movie, imdbId: undefined }],
  ["noLanguage", { ...movie, langs: [], filename: undefined, year: undefined }],
]) {
  const real = globalThis.fetch;
  globalThis.fetch = answer(q);
  const results = [];
  for (const [id, run] of [
    ["opensubtitles", () => os3.searchOpenSubtitlesV3(q)],
    ["wyzie", () => wyzie.searchWyzie(q, answer(q))],
    [
      "podnapisi",
      async () => (await sources.podnapisiSource.search(q, ctx)).map((c) => sources.toSubResult(c)),
    ],
    [
      "subdl",
      async () => (await subdl.searchSubdl(q, ctx, answer(q))).map((c) => sources.toSubResult(c)),
    ],
    [
      "gestdown",
      async () => (await sources.gestdownSource.search(q, ctx)).map((c) => sources.toSubResult(c)),
    ],
    [
      "subsource",
      async () =>
        (await subsource.searchSubsource(q, ctx, answer(q))).map((c) => ({
          ...sources.toSubResult(c),
          downloadAuth: c.downloadAuth ? {} : undefined,
        })),
    ],
  ]) {
    asked = [];
    const out = clean(await run());
    results.push({ id, asked, out });
  }
  globalThis.fetch = real;
  everything[name] = results.flatMap((r) => r.out);
  providers.push({ name, query: q, results });
}

// The order, over what the providers gave and over shuffled made-up lists.
const orders = [];
const hintsOf = (q) => ({ release: q.filename ?? null });
for (const p of providers) {
  const list = everything[p.name];
  orders.push({
    langs: p.query.langs,
    film: p.query.filename ?? null,
    list,
    out: search
      .deduplicateAndRankSubtitleResults(list, p.query.langs, hintsOf(p.query))
      .map((r) => [r.source, r.id]),
  });
}
const rnd = random(7);
const pick = (a) => a[Math.floor(rnd() * a.length)];
const RELEASES = [
  "Film.2019.1080p.BluRay.x264-SPARKS",
  "Film.2019.WEB-DL.1080p-NTB",
  "Film.2019.HDTV",
  "Film.S01E02.WEBRip",
  "Film.S01E03.WEB-DL",
  "Film.Extended.BluRay",
  "Film Directors Cut",
  undefined,
  "Film.2160p.REMUX.DV-FraMeSToR",
  "Film.720p.WEB.PROPER",
];
for (let n = 0; n < 40; n++) {
  const list = Array.from(
    { length: 3 + Math.floor(rnd() * 25) },
    (_, i) =>
      clean([
        {
          id: `i${i}`,
          url: `https://s.example/${Math.floor(rnd() * 14)}.srt`,
          lang: pick(["en", "eng", "de", "pt-br", "pt", "fr"]),
          source: pick(["addon", "opensubtitles", "wyzie", "subdl", "subsource", "podnapisi"]),
          title: pick(["A", "B", "Subs", undefined]),
          release: pick(RELEASES),
          hearingImpaired: pick([true, false, undefined]),
          downloads: pick([undefined, 5, 5, 80]),
          format: pick([undefined, "srt"]),
          hash: rnd() < 0.05 ? "moviehash" : undefined,
          providerMatch:
            rnd() < 0.3
              ? {
                  score: pick([0.6, 0.9, 80]),
                  confidence: pick(["low", "high", "medium"]),
                  matchedBy: ["id"],
                  reasons: ["r"],
                }
              : undefined,
        },
      ])[0],
  );
  const langs = pick([["en"], ["pt-br", "en"], [], ["it"], ["de", "en"]]);
  const film = pick([RELEASES[0], RELEASES[1], "Film.S01E02.1080p.WEB-DL", null]);
  orders.push({
    langs,
    film,
    list,
    out: search
      .deduplicateAndRankSubtitleResults(list, langs, film == null ? undefined : { release: film })
      .map((r) => [r.source, r.id]),
  });
}
write("subtitles-sources.json", {
  bodies,
  providers: providers.map((p) => ({ ...p, query: clean([p.query])[0] })),
  orders,
});

// What the player may start with by itself, and what an add-on's offer to translate would make.
const ranking = await load("candidate-ranking.ts");
const choices = [];
for (let n = 0; n < 60; n++) {
  const list = Array.from(
    { length: 2 + Math.floor(rnd() * 20) },
    (_, i) =>
      clean([
        {
          id: `i${i}`,
          url: `https://s.example/${i}.srt`,
          lang: pick(["en", "eng", "de", "pt-br", "pt", "fr", "Make Hindi (AI)"]),
          source: pick(["addon", "opensubtitles", "wyzie", "subdl"]),
          title: pick(["A", "B", undefined]),
          release: pick(RELEASES),
          hearingImpaired: pick([true, false, undefined]),
          forced: rnd() < 0.08 || undefined,
          foreignOnly: rnd() < 0.05 || undefined,
          downloads: pick([undefined, 5, 80]),
          hash: rnd() < 0.05 ? "moviehash" : undefined,
          season: pick([undefined, undefined, 1, 2]),
          episode: pick([undefined, undefined, 2, 3]),
          episodeConfirmed: pick([undefined, true]),
          machineTranslated: pick([undefined, true]),
          fromTrusted: pick([undefined, true]),
          rating: pick([undefined, { score: 4, total: 9 }]),
          providerMatch:
            rnd() < 0.4
              ? {
                  score: pick([0.6, 0.9, 80]),
                  confidence: pick(["unknown", "low", "medium", "high", "exact"]),
                }
              : undefined,
        },
      ])[0],
  );
  const langs = pick([["en"], ["pt-br", "en"], [], ["it"], ["de", "en"]]);
  const film = pick([RELEASES[0], RELEASES[1], "Film.S01E02.1080p.WEB-DL"]);
  const [season, episode] = pick([
    [undefined, undefined],
    [1, 2],
  ]);
  choices.push({
    langs,
    film,
    season: season ?? null,
    episode: episode ?? null,
    list,
    out: ranking
      .rankSubtitleCandidates(list, langs, { release: film, season, episode })
      .map((r) => r.id),
  });
}
const offers = [
  "Make Hindi",
  "make Spanish (Latin America) (SPN)",
  "Make Hindi (AI)",
  "Make Klingon",
  "Make German [AI]",
  "English",
  "make",
  "",
  "Make Portuguese (Brazil)",
].map((l) => [l, lang.generatedOfferLanguageCode(l)]);
write("subtitles-choice.json", { choices, offers });
void contract;
console.log("recorded", words.files.length, words.encoding.length, providers.length, orders.length);
