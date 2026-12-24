// The current app's request log, for the native Mac app's tests
// (macos/Harbor/Tests/HarborKitTests/Trouble). From the root:
// node --import ./scripts/node-test-environment.mjs --experimental-loader ./scripts/node-test-loader.mjs scripts/native-trouble-goldens.mjs [--check]
import { readFileSync, writeFileSync } from "node:fs";
import { formatRequestLog, shortenRequestUrl } from "../src/lib/request-log.ts";

const addresses = [
  "https://api.themoviedb.org/3/movie/550?api_key=0123456789abcdef0123456789abcdef",
  "https://image.tmdb.org/t/p/w500/abc.jpg",
  "http://user:pass@tv.example.org:8080/live/user/pass/1.ts",
  "https://tv.example.org/get.php?username=a&password=b",
  "https://v3-cinemeta.strem.io/catalog/movie/top.json",
  "https://torrentio.strem.fun/realdebrid=ABCDEF/stream/movie/tt1.json",
  "https://torrentio.strem.fun/ABCDEFGHIJKLMNOP",
  "https://someone-comet.elfhosted.com/eyJhIjoxfQ/manifest.json",
  "https://elfhosted.com/",
  "https://my-relay.someone.workers.dev/health",
  "http://127.0.0.1:11471/0123456789abcdef0123456789abcdef01234567/0",
  "http://localhost:32400",
  "http://192.168.1.20:32400/library/sections",
  "http://100.100.1.2:8096/Items",
  "http://172.20.0.4/items",
  "http://81.2.3.4:8096/items",
  "http://[fd00::1]:8096/items",
  "http://[2001:db8::1]/items",
  "http://nas:8096/Items/1",
  "http://jellyfin.local/items",
  "https://0123456789abcdef.example.com/file/x",
  "https://plex-1234567890abcdefgh.example.com/x",
  "https://a.averyveryverylonglabelindeed.example.com/9999/y",
  "https://example.com/12345",
  "https://example.com/Movie",
  "data:image/png;base64,AAAA",
  "wss://relay.example.com/room/ABCD",
  "not an address",
];

const entry = (at, ms, via, kind, url, status, bytes) => {
  const { host, path } = shortenRequestUrl(url);
  return { at, ms, via, kind, host, path, status, bytes };
};
const start = Date.UTC(2026, 11, 24, 9, 30, 0, 125);
const app = [
  entry(start + 9000, 1520.4, "app", "GET", addresses[0], "200", 15230),
  entry(start + 8000, 90.5, "app", "GET", addresses[4], "200", 512),
  entry(start + 7000, 25000, "app", "GET", addresses[7], "timeout", -1),
  entry(start + 6000, 310, "app", "POST", addresses[9], "503", 88),
  entry(start + 5000, 12.49, "app", "GET", addresses[0], "404", 0),
];
const page = Array.from({ length: 45 }, (_, i) =>
  entry(
    start + i * 37,
    20 + i * 7.5,
    "page",
    "img",
    addresses[1],
    i % 9 ? "200" : "",
    1024 * 40 * i,
  ),
).reverse();
const base = {
  capacity: { app: 300, page: 300 },
  appVersion: "1.0.54 (900)",
  os: "macOS 27.2.0",
  now: start + 60000,
  memory: "harbor 210 MB",
  longTasks: { supported: false, rows: [], totalCount: 0, totalMs: 0 },
  ipc: { count: 0, ms: 0 },
};
// The native app has no web view whose long tasks could be told.
const text = (input) =>
  formatRequestLog({ ...base, ...input })
    .split("\n")
    .filter((l) => !l.startsWith("Long tasks:"))
    .join("\n");

const out =
  JSON.stringify(
    {
      addresses: addresses.map((a) => [a, shortenRequestUrl(a)]),
      app,
      page,
      full: text({ app, page, dropped: { app: 2, page: 17 } }),
      empty: text({ app: [], page: [], dropped: { app: 0, page: 0 } }),
    },
    null,
    1,
  ) + "\n";
const file = new URL(
  "../macos/Harbor/Tests/HarborKitTests/Fixtures/request-log.json",
  import.meta.url,
);
if (process.argv.includes("--check")) {
  if (readFileSync(file, "utf8") !== out) {
    console.error("request-log.json is out of date");
    process.exit(1);
  }
} else writeFileSync(file, out);
