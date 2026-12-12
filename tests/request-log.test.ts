import assert from "node:assert/strict";
import test from "node:test";
import {
  LongTaskTally,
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
  assert.equal(show("http://127.0.0.1:11470/stats.json"), "http://127.0.0.1:11470/stats.json");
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
  entries.push(entry({ ms: 12, host: "img.example", via: "page", kind: "img", status: "" }));
  const text = formatRequestLog({
    entries: entries.slice().reverse(),
    dropped: 0,
    capacity: 400,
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
  assert.ok(!text.includes("?"));
});

test("an unsupported long-task observer and an empty log read plainly", () => {
  const text = formatRequestLog({
    entries: [],
    dropped: 0,
    capacity: 400,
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
