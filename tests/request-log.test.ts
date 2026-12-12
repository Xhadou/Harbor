import assert from "node:assert/strict";
import test from "node:test";
import {
  LongTaskTally,
  PendingFetches,
  RequestRing,
  formatRequestLog,
  shortenRequestUrl,
  type RequestEntry,
} from "../src/lib/request-log";

const show = (raw: string) => {
  const s = shortenRequestUrl(raw);
  return `${s.host}${s.path}`;
};

test("shortening keeps the host and the first path part and drops queries and fragments", () => {
  assert.equal(show("https://image.tmdb.org/t/p/w500/abc.jpg?x=1#y"), "image.tmdb.org/t/…");
  assert.equal(
    show("https://v3-cinemeta.strem.io/meta/series/tt0903747.json"),
    "v3-cinemeta.strem.io/meta/…",
  );
  assert.equal(show("https://api.themoviedb.org/3"), "api.themoviedb.org/3");
  assert.equal(show("https://example.com/"), "example.com/");
  assert.equal(show("http://127.0.0.1:11470/stats.json"), "http://localhost:11470/stats.json");
  assert.equal(show("http://localhost:11470/"), "http://localhost:11470/");
  assert.equal(show("https://api.trakt.tv/sync/history"), "api.trakt.tv/sync/…");
  assert.equal(show("https://example.com/2024/x"), "example.com/2024/…");
});

test("only known structural path words survive; names, logins and short keys are masked", () => {
  const cases: Array<[string, string, string[]]> = [
    ["https://letterboxd.com/janedoe/films/", "letterboxd.com/:id/…", ["janedoe"]],
    ["https://addon.example/aB3-dE5_fG7h/manifest.json", "addon.example/:id/…", ["aB3-dE5_fG7h"]],
    ["https://addon.example/my_api_key_1/manifest.json", "addon.example/:id/…", ["my_api_key_1"]],
    [
      "http://iptv.example:8080/john123/pass456/1234.ts",
      "http://iptv.example/:id/…",
      ["john123", "pass456", "8080"],
    ],
    ["https://host.example/123456/x", "host.example/:id/…", ["123456"]],
  ];
  for (const [raw, expected, secrets] of cases) {
    const out = show(raw);
    assert.equal(out, expected, raw);
    for (const secret of secrets) assert.ok(!out.includes(secret), `${raw} -> ${out}`);
  }
});

test("device, private and tunnel host names never show", () => {
  const cases: Array<[string, string]> = [
    ["http://janes-macbook.local:8096/Items", "http://<lan-host>/Items"],
    ["http://nas.lan/x", "http://<lan-host>/:id"],
    ["http://media.home.arpa/x", "http://<lan-host>/:id"],
    ["http://mediabox:8096/x", "http://<lan-host>/:id"],
    ["http://10.0.0.5:8096/x", "http://<lan-ip>/:id"],
    ["http://172.20.1.1/x", "http://<lan-ip>/:id"],
    ["http://100.101.102.103/x", "http://<lan-ip>/:id"],
    ["http://[fd12:3456::1]:8096/x", "http://<lan-ip>/:id"],
    ["http://[2001:db8::7]/x", "http://<ip>/:id"],
    ["http://[::1]:11470/stats.json", "http://localhost:11470/stats.json"],
    [
      "https://quiet-river-1234.trycloudflare.com/manifest.json",
      "<account>.trycloudflare.com/manifest.json",
    ],
    ["https://abcd-12-34.ngrok-free.app/x", "<account>.ngrok-free.app/:id"],
    ["https://myname.loca.lt/x", "<account>.loca.lt/:id"],
    ["https://box.tail1234.ts.net/x", "<account>.ts.net/:id"],
    ["https://janedoe.duckdns.org/x", "<account>.duckdns.org/:id"],
  ];
  for (const [raw, expected] of cases) assert.equal(show(raw), expected, raw);
});

test("user info, ports and very long addresses are dropped", () => {
  assert.equal(show("https://jane:pw@api.example.com:8443/v1/x"), "api.example.com/v1/…");
  const long = `https://cdn.example.com/${"a".repeat(5000)}/${"b".repeat(5000)}?k=${"c".repeat(5000)}`;
  const out = show(long);
  assert.equal(out, "cdn.example.com/:id/…");
  assert.ok(out.length < 40);
});

test("no token, key, password or email in a URL survives shortening", () => {
  const cases: Array<[string, string[]]> = [
    [
      "https://torrentio.strem.fun/providers=yts|realdebrid=RDKEY123456789/manifest.json",
      ["RDKEY123456789", "realdebrid", "providers"],
    ],
    [
      "https://api.real-debrid.com/rest/1.0/user?auth_token=SECRETTOKENVALUE",
      ["SECRETTOKENVALUE", "auth_token"],
    ],
    ["https://user:hunter2@host.example/path", ["user", "hunter2"]],
    ["https://host.example/key/abcd1234/stream", ["abcd1234"]],
    ["https://host.example/token/shorty", ["shorty"]],
    ["https://host.example/apikey/k1/x", ["k1"]],
    ["https://addon.example/eyJhbGciOiJIUzI1NiJ9eyJzdWIiOiIxIn0/manifest.json", ["eyJhbGci"]],
    [
      "https://cdn.torbox.app/123e4567-e89b-12d3-a456-426614174000/file.mkv",
      ["123e4567", "file.mkv"],
    ],
    ["https://host.example/someone@example.com/list", ["someone", "example.com/"]],
    ["https://host.example/someone%40example.com/x", ["someone", "%40"]],
    ["https://host.example/deadbeefcafebabe1234/x", ["deadbeefcafebabe1234"]],
    ["https://host.example/Ab3dEf9hIj2kLm7n", ["Ab3dEf9hIj2kLm7n"]],
    ["https://host.example/@myhandle", ["myhandle"]],
    ["https://jane-doe.elfhosted.com/manifest.json", ["jane-doe"]],
    ["https://api.example.com/v1?api_key=ABCDEF&email=a%40b.c#frag", ["ABCDEF", "a%40b", "frag"]],
    ["https://host.example/a/b?password=pw", ["password", "pw"]],
    ["https://203.0.113.9/x", ["203.0.113.9"]],
    ["http://192.168.1.20:8096/Items", ["192.168.1.20"]],
  ];
  for (const [raw, secrets] of cases) {
    const out = show(raw);
    for (const secret of secrets) {
      assert.ok(!out.includes(secret), `${raw} -> ${out} still has ${secret}`);
    }
    assert.ok(!out.includes("?") && !out.includes("#"), out);
  }
});

test("non-network addresses keep only their scheme", () => {
  assert.equal(show("data:image/png;base64,AAAA"), "data:");
  assert.equal(show("blob:http://localhost/1234-5678"), "blob:");
  assert.equal(show("not a url at all"), "(unreadable address)");
});

const entry = (over: Partial<RequestEntry>): RequestEntry => ({
  at: Date.UTC(2026, 11, 13, 10, 0, 0),
  ms: 100,
  via: "bridge",
  kind: "GET",
  host: "a.example",
  path: "/x",
  status: "200",
  bytes: -1,
  ...over,
});

test("a page fetch the app already logged is skipped once per expected request", () => {
  const pending = new PendingFetches(2);
  pending.expect("https://a.example/x");
  pending.expect("https://a.example/x");
  assert.equal(pending.take("https://a.example/x"), true);
  assert.equal(pending.take("https://a.example/x"), true);
  assert.equal(pending.take("https://a.example/x"), false);
  pending.expect("https://a.example/1");
  pending.expect("https://a.example/2");
  pending.expect("https://a.example/3");
  assert.equal(pending.take("https://a.example/1"), false, "oldest is released past the limit");
  assert.equal(pending.take("https://a.example/3"), true);
});

test("the ring keeps the newest entries, newest first, and counts what it dropped", () => {
  const ring = new RequestRing(3);
  for (let i = 1; i <= 5; i += 1) ring.push(entry({ ms: i }));
  assert.deepEqual(
    ring.newestFirst().map((e) => e.ms),
    [5, 4, 3],
  );
  assert.equal(ring.dropped, 2);
  assert.equal(ring.size, 3);
});

test("long tasks are tallied per minute and pruned to the last hour", () => {
  const tally = new LongTaskTally(60);
  const base = Date.UTC(2026, 11, 13, 10, 0, 0);
  tally.record(base + 1_000, 80);
  tally.record(base + 2_000, 120);
  tally.record(base + 61_000, 55);
  const rows = tally.rows();
  assert.deepEqual(
    rows.map((r) => [r.count, r.ms]),
    [
      [2, 200],
      [1, 55],
    ],
  );
  assert.equal(tally.totalCount, 3);
  assert.equal(tally.totalMs, 255);
  tally.record(base + 2 * 60 * 60_000, 60);
  assert.equal(tally.rows().length, 1);
});

test("the summary lists the slowest, per-host p95 and failures, then everything newest first", () => {
  const entries: RequestEntry[] = [];
  for (let i = 1; i <= 20; i += 1) {
    entries.push(entry({ at: entry({}).at + i, ms: i * 10, host: "a.example" }));
  }
  entries.push(entry({ ms: 5000, host: "slow.example", status: "timeout", at: entry({}).at + 50 }));
  entries.push(entry({ ms: 30, host: "slow.example", status: "503", at: entry({}).at + 60 }));
  const page = [
    entry({ ms: 14, host: "late.example", via: "page", kind: "img", at: entry({}).at + 55 }),
    entry({ ms: 12, host: "img.example", via: "page", kind: "img", status: "" }),
  ];
  const text = formatRequestLog({
    app: entries.slice().reverse(),
    page,
    dropped: { app: 3, page: 7 },
    capacity: { app: 300, page: 300 },
    appVersion: "1.2.3",
    os: "macos 26.1",
    now: Date.UTC(2026, 11, 13, 10, 5, 0),
    memory: "harbor 120 MB, web view 300 MB, total 420 MB of 16.0 GB",
    longTasks: { supported: true, rows: [], totalCount: 0, totalMs: 0 },
    ipc: { count: 0, ms: 0 },
  });
  assert.match(text, /^Harbor request log/);
  assert.match(text, /App: 1\.2\.3/);
  assert.match(text, /OS: macos 26\.1/);
  assert.match(text, /Memory: harbor 120 MB/);
  const slowest = text.slice(text.indexOf("SLOWEST"), text.indexOf("PER HOST"));
  assert.ok(slowest.indexOf("slow.example") < slowest.indexOf("a.example/x"), slowest);
  const perHost = text.slice(text.indexOf("PER HOST"), text.indexOf("ALL REQUESTS"));
  // a.example: 10..200 ms, nearest-rank p95 is the 19th of 20 values.
  assert.match(perHost, /\s20\s+100ms\s+190ms\s+0\s+a\.example/);
  assert.match(perHost, /\s2\s+\S+\s+5000ms\s+2\s+slow\.example/);
  const all = text.slice(text.indexOf("ALL REQUESTS"));
  assert.ok(all.indexOf("slow.example") < all.indexOf("a.example"));
  // App requests and page loads are merged by time.
  const order = all
    .split("\n")
    .slice(1)
    .map((l) => l.trim().split(/\s+/).pop());
  assert.deepEqual(order.slice(0, 3), ["slow.example/x", "late.example/x", "slow.example/x"]);
  assert.equal(order.at(-1), "img.example/x");
  assert.match(text, /App requests kept: 22 \(the last 300; 3 older ones dropped\)/);
  assert.match(text, /Page loads kept: 2 \(the last 300; 7 older ones dropped\)/);
  assert.ok(!text.includes("?"));
});

test("an unsupported long-task observer and an empty log read plainly", () => {
  const text = formatRequestLog({
    app: [],
    page: [],
    dropped: { app: 0, page: 0 },
    capacity: { app: 300, page: 300 },
    appVersion: "dev",
    os: "unknown",
    now: 0,
    memory: "not available",
    longTasks: { supported: false, rows: [], totalCount: 0, totalMs: 0 },
    ipc: { count: 0, ms: 0 },
  });
  assert.match(text, /Long tasks: not measured by this web view/);
  assert.match(text, /\(no requests recorded yet\)/);
});
