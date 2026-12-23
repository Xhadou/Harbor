// The sandbox the native Mac app runs plugins in, taken from the current app's own, and what the
// current app makes of repositories, answers and headers, for the Swift port to be held against.
//
//   node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs \
//     scripts/native-plugins.mjs [--check]
//
// --check writes nothing, and fails when macos/Harbor/Plugins is out of date.

import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import path from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import ts from "typescript";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const src = (p) => import(pathToFileURL(path.join(root, "src", p)).href);
const { SANDBOX_SOURCE } = await src("lib/manga/plugins/sandbox.ts");
const prelude = await src("lib/streams/plugins/provider-compat/prelude.ts");
const manifest = await src("lib/streams/plugins/manifest.ts");
const { toStreams, syntheticFilename } = await src("lib/streams/plugins/adapter.ts");
const { assertSafeUrl } = await src("lib/manga/plugins/host-http.ts");
const { sameSiteHost } = await src("lib/same-site-host.ts");

// The provider wrapper around a plugin's code: what comes before its name, between, and after its code.
const META = { id: "@id@", name: "@name@", settings: {} },
  CODE = "@code@";
const whole = prelude.composeProviderSource(CODE, META);
const [head, rest] = whole.split(JSON.stringify(META)),
  [middle, tail] = rest.split(JSON.stringify(CODE));
const parse = ts
  .transpileModule(readFileSync(path.join(root, "src/lib/manga/plugins/host-parse.ts"), "utf8"), {
    compilerOptions: { module: "ESNext", target: "ES2022" },
  })
  .outputText.replace(/^export /gm, "");
// WebKit's stacks leave out what went wrong, so a plugin that can't start says its message instead.
const stack = "String(err && err.stack ? err.stack : err)";
if (SANDBOX_SOURCE.split(stack).length !== 2)
  throw new Error("the sandbox reports start errors differently now");
// The trackers nothing here asks.
const listed = readFileSync(path.join(root, "src/lib/privacy/blocklist.ts"), "utf8");
const names = (start) =>
  [
    ...listed
      .slice(listed.indexOf(start))
      .split("]")[0]
      .matchAll(/"([^"]+)"/g),
  ].map((m) => m[1]);
const blocked = { hosts: names("const BLOCKED_HOSTS"), suffixes: names("const BLOCKED_SUFFIXES") };
const files = {
  "sandbox.js": SANDBOX_SOURCE.replace(stack, "String(err)"),
  "parse.js": parse,
  "wrap.json":
    JSON.stringify({
      version: prelude.PRELUDE_VERSION,
      harbor: prelude.composeHarborSource(""),
      provider: [head, middle, tail],
      blocked,
    }) + "\n",
};
const out = path.join(root, "macos/Harbor/Plugins");
if (process.argv.includes("--check")) {
  const stale = Object.entries(files).filter(
    ([n, t]) => !existsSync(path.join(out, n)) || readFileSync(path.join(out, n), "utf8") !== t,
  );
  if (stale.length) {
    console.error("out of date:", stale.map(([n]) => n).join(", "));
    process.exit(1);
  }
  console.log("plugin sandbox up to date");
  process.exit(0);
}
mkdirSync(out, { recursive: true });
for (const [n, t] of Object.entries(files)) writeFileSync(path.join(out, n), t);

const answer = (fn) => {
  try {
    return { value: fn() ?? null };
  } catch (e) {
    return { error: e.code ?? "error" };
  }
};
const urls = [
  "https://github.com/user/repo",
  "github.com/user/repo.git",
  "https://github.com/user/repo/tree/dev/sub/",
  "https://github.com/user/repo/blob/main/x/manifest.json?a=1#b",
  "https://raw.githubusercontent.com/user/repo/main/manifest.json",
  "https://example.org",
  "https://example.org/a/",
  " https://example.org/a/list.JSON ",
  "http://example.org/x",
  "cloudstreamrepo://example.org/x",
  "",
  "ftp://x",
  "https://gitlab.com/u/r/-/raw/main/m.json",
  "https://EXAMPLE.org/a b/",
  "https://www.example.org/manifest.json",
];
const repos = [
  {
    name: "Mine",
    homepage: "https://example.org",
    type: "stream",
    plugins: [
      {
        id: "a",
        name: "A",
        entry: "a.js",
        version: " 1.2 ",
        sha256: "AB".repeat(32),
        icon: "i.png",
        types: ["films", "movie", "tv"],
        lang: "en",
        hosts: ["Example.ORG"],
        settings: true,
        timeoutMs: 90000,
      },
      {
        id: "b",
        name: "B",
        entry: "https://other.example/b.js",
        enabled: false,
        nsfw: true,
        idPrefixes: ["kitsu:"],
        sha256: "nope",
        lang: ["de", "", 4],
        types: ["nonsense"],
        timeoutMs: -1,
        description: 7,
      },
      { id: "c", name: "", entry: "c.js" },
      null,
      "x",
      { id: "d", name: "D" },
    ],
  },
  {
    scrapers: [
      {
        id: "s",
        name: "S",
        filename: "providers/s.js",
        version: "2",
        logo: "https://l.example/s.png",
        contentLanguage: ["en"],
        supportedTypes: ["tv"],
        hasSettings: true,
        formats: ["mkv", "mp4"],
        limited: true,
        notes: "slow",
      },
      {
        filename: "t.min.js",
        enabled: false,
        adult: true,
        supportedFormats: "m3u8",
        supportedPlatforms: ["ios"],
      },
      { id: "nofile" },
    ],
  },
  [{ filename: "bare.js" }, { x: 1 }],
  { pluginLists: ["https://x.example/plugins.json"] },
  { plugins: [{ url: "https://x.example/a.cs3" }] },
  { id: "org.x", version: "1", resources: ["stream"], types: ["movie"] },
  { type: "manga", plugins: [] },
  { type: "stream", plugins: [] },
  { anything: 1 },
  [],
  "text",
  null,
];
const AT = "https://raw.githubusercontent.com/user/repo/main/manifest.json";
const HASH = "0123456789ABCDEF0123456789abcdef01234567";
const film = {
  type: "movie",
  id: "tt1",
  ids: ["tt1"],
  title: "The Long/Night",
  year: 2001,
  season: null,
  episode: null,
  absoluteEpisode: null,
};
const show = { ...film, type: "series", title: "A Show", season: 1, episode: 12 };
const anime = { ...film, type: "series", title: "Ani", absoluteEpisode: 7 };
const answers = [
  [
    film,
    [
      {
        url: "https://cdn.example/a.mp4",
        quality: "1080p",
        size: "1,5 GB",
        language: ["en", "de"],
        provider: "P",
        headers: {
          Referer: "https://cdn.example/",
          "user-agent": "UA",
          Host: "x",
          "X-Harbor-A": "1",
          "Bad Name": "1",
          "x-list": "a,b",
          cookie: "a=b\r\nc",
        },
      },
      {
        url: "https://cdn.example.org/b.mkv",
        title: "The Long Night 2001 1080p",
        size: 123.6,
        seeders: 4.4,
        headers: { origin: "https://other.example.com", referer: "https://sub.example.org/x" },
        bingeGroup: "g",
        expiresAt: 99,
      },
      {
        url: "https://cdn.example/c.mkv",
        filename: "The.Long.Night.2001.mkv",
        description: "one\ntwo",
        quality: "Full HD",
      },
      {
        infoHash: HASH,
        fileIdx: 2,
        sources: ["tracker:udp://t.example:80", 4],
        url: "https://cdn.example/ignored",
      },
      { url: `magnet:?xt=urn:btih:${HASH}&dn=x&tr=udp%3A%2F%2Ft.example%3A80&tr=` },
      { url: "magnet:?xt=urn:btih:AERUKZ4JVPG66AJDIVTYTK6N54ASGRLH" },
      { sources: [`dht:${HASH}`], quality: "4K" },
      { ytId: "abc" },
      { externalUrl: "https://page.example/" },
      { externalUrl: "file:///etc/passwd" },
      { url: "http://127.0.0.1/x" },
      { url: "http://192.168.1.1/x" },
      { url: "http://[::1]/x" },
      { url: "http://nas.local/x" },
      { url: "file:///x" },
      { url: "javascript:1" },
      null,
      "x",
      {},
      {
        url: "https://cdn.example/d",
        name: "[object Object]",
        title: {},
        quality: 720,
        subtitles: [{ url: "https://s.example/a.srt", lang: "en" }, { url: "ftp://x" }],
      },
    ],
  ],
  [
    show,
    {
      streams: [
        { url: "https://cdn.example/a.mp4" },
        { url: "https://cdn.example/b.mp4", title: "A Show S01E12", language: "en" },
      ],
    },
  ],
  [anime, [{ url: "https://cdn.example/a.mp4", quality: "480p" }]],
  [film, "nothing"],
  [film, null],
];
const hosts = [
  ["a.example.com", "b.example.com"],
  ["example.com", "example.org"],
  ["a.co.uk", "b.co.uk"],
  ["x.a.co.uk", "y.a.co.uk"],
  ["a.github.io", "b.github.io"],
  ["x.a.github.io", "a.github.io"],
  ["a.workers.dev", "b.workers.dev"],
  ["1.2.3.4", "1.2.3.4"],
  ["1.2.3.4", "9.9.3.4"],
  ["a.com.au", "b.com.au"],
  ["cdn.site.to", "site.to"],
  ["a.pages.dev", "b.pages.dev"],
  ["Site.TO.", "site.to"],
  ["a.vercel.app", "b.vercel.app"],
  ["localhost", "a.localhost"],
  ["com", "com"],
  ["a.s3.amazonaws.com", "b.s3.amazonaws.com"],
  ["a.ne.jp", "b.ne.jp"],
  ["x.edu.pl", "y.edu.pl"],
  ["", "a.com"],
];
const safe = [
  "https://example.org/a",
  "http://10.0.0.1/",
  "http://172.16.0.1",
  "http://172.32.0.1/",
  "http://169.254.1.1",
  "http://100.64.0.1",
  "http://0.0.0.0",
  "http://[::1]",
  "http://[fe80::1]",
  "http://[fd00::1]",
  "http://[::ffff:10.0.0.1]",
  "http://localhost",
  "http://a.localhost",
  "http://x.internal",
  "https://www.google-analytics.com/x",
  "ftp://example.org",
  "file:///x",
  "nonsense",
  "http://2130706433/",
  "http://0x7f.1/",
  "http://[64:ff9b::7f00:1]/",
];
const ctx = (req) => ({
  req,
  addonId: "plugin:x.a",
  addonName: "A",
  addonUrl: "harbor-plugin://plugin:x.a",
  pluginName: "Plug",
});
const golden = {
  urls: urls.map((u) => {
    const r = answer(() => manifest.normalizeRepoUrl(u));
    return {
      in: u,
      ...r,
      candidates: r.value ? manifest.repoUrlCandidates(r.value) : null,
      title: r.value ? manifest.repoTitle("Repository", r.value) : null,
    };
  }),
  repos: repos.map((r) => ({ in: r, ...answer(() => manifest.parseStreamRepoManifest(r, AT)) })),
  at: AT,
  id: manifest.pluginIdFor(AT, "a"),
  answers: answers.map(([req, raw]) => ({
    req,
    raw,
    name: syntheticFilename(req, "720p", "en"),
    streams: toStreams(raw, ctx(req)),
  })),
  hosts: hosts.map(([a, b]) => [a, b, sameSiteHost(a, b)]),
  safe: safe.map((u) => ({ in: u, ok: "value" in answer(() => assertSafeUrl(u)) })),
};
writeFileSync(
  path.join(root, "macos/Harbor/Tests/HarborKitTests/Fixtures/plugins.json"),
  JSON.stringify(golden, null, 1) + "\n",
);
console.log(
  "written",
  Object.values(files).map((t) => t.length),
  golden.hosts.map((h) => `${h[0]}~${h[1]}=${h[2]}`).join(" "),
  golden.safe.map((s) => `${s.in}=${s.ok}`).join(" "),
);
