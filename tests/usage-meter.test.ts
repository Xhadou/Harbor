import assert from "node:assert/strict";
import test from "node:test";
import { sumOf, titlesOf } from "../src/lib/usage/book.ts";
import { claimUse, counts, noteLoads, noteUse, takeWindowUses } from "../src/lib/usage/counted.ts";
import {
  UsageMeter,
  type NativeUse,
  type Playing,
  type TorrentBase,
  type TorrentTraffic,
  type UsageSource,
  type UseOwner,
} from "../src/lib/usage/meter.ts";
import { counted } from "../src/lib/usage/plugin-fetch.ts";

const TODAY = "2026-12-30";
const film: Playing = {
  kind: "film",
  title: "tt1",
  named: { name: "Film A" },
  profile: "p1",
  quality: "1080p",
};
const show: Playing = { kind: "film", title: "tt2", named: { name: "Show B" }, profile: "p1" };

function stand(file: string | null = null) {
  const desk = {
    file,
    broken: false,
    stuck: false,
    now: new Date(2026, 11, 30, 20, 0),
    native: [] as NativeUse[],
    torrents: [] as TorrentTraffic[],
    base: {} as TorrentBase,
    downloads: {} as Record<string, UseOwner>,
    hashes: {} as Record<string, UseOwner>,
    writes: 0,
  };
  const source: UsageSource = {
    read: async () => {
      if (desk.broken) throw new Error("locked");
      return desk.file;
    },
    write: async (text) => {
      if (desk.stuck) throw new Error("disk full");
      desk.file = text;
      desk.writes += 1;
    },
    native: async () => desk.native.splice(0),
    window: takeWindowUses,
    torrents: async () => desk.torrents,
    download: (id) => desk.downloads[id] ?? null,
    torrentDownload: (hash) => desk.hashes[hash] ?? null,
    torrentBase: () => desk.base,
    keepTorrentBase: (base) => {
      desk.base = base;
    },
    now: () => desk.now,
  };
  const use = (kind: NativeUse["kind"], received: number, of: string | null = null) =>
    desk.native.push({ kind, of, received, sent: 0 });
  return { desk, use, meter: new UsageMeter(source), source };
}

test("this device and the home network don't count", () => {
  // The same list as src-tauri/src/usage_tests.rs.
  for (const url of [
    "http://127.0.0.1:11470/a",
    "http://localhost:1420/x",
    "http://ipc.localhost/a",
    "http://[::1]:80/",
    "http://10.1.2.3/film.mkv",
    "http://172.16.0.1/",
    "http://172.31.255.255/",
    "http://192.168.1.10:8096/",
    "http://169.254.1.1/",
    "http://[fd00::1]/",
    "http://[fe80::1]/",
    "http://[::ffff:192.168.1.1]/",
    "http://nas.local/film.mkv",
    "file:///C:/Films/a.mkv",
    "/Users/a/film.mkv",
    "C:\\Films\\a.mkv",
    "",
    "blob:http://tauri.localhost/1",
    "data:image/png;base64,AAAA",
    "asset://localhost/a.png",
  ])
    assert.equal(counts(url), false, url);
  for (const url of [
    "https://example.com/film.mkv",
    "http://172.32.0.1/",
    "http://8.8.8.8/",
    "http://[2606:4700::1]/",
    "rtmp://live.example.com/a",
    "https://local.example.com/",
  ])
    assert.equal(counts(url), true, url);
});

test("what comes in belongs to what plays, and goes to the next title from there on", async () => {
  const { meter, use } = stand();
  meter.setPlaying(film);
  await meter.settle();
  use("film", 1000);
  meter.played(600);
  meter.setPlaying(show);
  await meter.settle();
  use("film", 50);
  use("other", 7);
  use("trailer", 9);
  await meter.settle();
  // The player closed; the last of it still comes in.
  meter.setPlaying(null);
  await meter.settle();
  use("film", 5);
  await meter.settle();
  const titles = titlesOf(meter.book!, "today", TODAY, "p1");
  assert.deepEqual(
    titles.map((t) => [t.name, t.total, t.quality, t.perHour]),
    [
      ["Film A", 1000, "1080p", 6000],
      ["Show B", 55, null, null],
    ],
  );
  assert.deepEqual(sumOf(meter.book!, "today", TODAY).kinds, { film: 1055, other: 7, trailer: 9 });
  assert.deepEqual(titlesOf(meter.book!, "today", TODAY, "p2"), []);
});

test("a film's data long after the player closed is nobody's title", async () => {
  const { meter, use, desk } = stand();
  meter.setPlaying(film);
  meter.setPlaying(null);
  desk.now = new Date(desk.now.getTime() + 120_000);
  use("film", 500);
  await meter.settle();
  assert.deepEqual(titlesOf(meter.book!, "today", TODAY, "p1"), []);
  assert.equal(sumOf(meter.book!, "today", TODAY).total, 500);
});

test("a live channel counts as live television", async () => {
  const { meter, use } = stand();
  meter.setPlaying({ ...film, kind: "live", title: "iptv:1" });
  await meter.settle();
  use("film", 80);
  await meter.settle();
  assert.deepEqual(sumOf(meter.book!, "today", TODAY).kinds, { live: 80 });
});

test("a download goes to its title, a removed one to none", async () => {
  const { meter, use, desk } = stand();
  desk.downloads.d1 = { kind: "download", title: "tt1", named: { name: "Film A" }, profile: "p1" };
  use("download", 300, "d1");
  use("download", 20, "gone");
  await meter.settle();
  assert.deepEqual(sumOf(meter.book!, "today", TODAY).kinds, { download: 320 });
  assert.equal(titlesOf(meter.book!, "today", TODAY, "p1")[0].total, 300);
});

test("a torrent counts both ways, once, for who plays or saves it", async () => {
  const { meter, desk, source } = stand();
  meter.setPlaying({ ...film, torrent: "AA" });
  await meter.settle();
  desk.torrents = [{ infoHash: "aa", received: 1000, sent: 100 }];
  await meter.settle();
  await meter.settle();
  desk.hashes.bb = { kind: "download", title: "tt2", named: { name: "Show B" }, profile: "p1" };
  desk.torrents = [
    { infoHash: "aa", received: 1500, sent: 200 },
    { infoHash: "bb", received: 70, sent: 0 },
  ];
  await meter.settle();
  // Closed long ago, still sending.
  meter.setPlaying(null);
  desk.now = new Date(desk.now.getTime() + 600_000);
  desk.torrents = [{ infoHash: "aa", received: 1500, sent: 900 }];
  await meter.settle();
  const sum = sumOf(meter.book!, "today", TODAY);
  assert.deepEqual([sum.received, sum.sent], [1570, 900]);
  assert.deepEqual(sum.kinds, { film: 2400, download: 70 });
  assert.equal(titlesOf(meter.book!, "today", TODAY, "p1")[0].total, 2400);
  await meter.save();

  // The page is loaded again while the program goes on: nothing counts twice.
  const again = new UsageMeter(source);
  await again.settle();
  assert.equal(sumOf(again.book!, "today", TODAY).total, 2470);
  // The program starts again: its sums begin at zero.
  desk.torrents = [{ infoHash: "aa", received: 40, sent: 0 }];
  await again.settle();
  assert.equal(sumOf(again.book!, "today", TODAY).total, 2510);
});

test("the book is written only when something changed, and again after a failure", async () => {
  const { meter, use, desk } = stand();
  use("other", 5);
  await meter.settle();
  desk.stuck = true;
  await assert.rejects(meter.save());
  desk.stuck = false;
  await meter.save();
  await meter.save();
  assert.equal(desk.writes, 1);
  await meter.settle();
  await meter.save();
  assert.equal(desk.writes, 1);
});

test("a damaged file starts a new book, one that can't be read now is left alone", async () => {
  const damaged = stand("{ not a book");
  damaged.use("other", 5);
  await damaged.meter.settle();
  assert.equal(damaged.meter.book!.since, TODAY);
  assert.equal(sumOf(damaged.meter.book!, "all", TODAY).total, 5);

  const locked = stand('{"since":"2026-01-01","lines":[],"titles":{}}');
  locked.desk.broken = true;
  locked.use("other", 5);
  await assert.rejects(locked.meter.settle());
  await locked.meter.save();
  assert.equal(locked.desk.writes, 0);
  locked.desk.broken = false;
  await locked.meter.settle();
  assert.equal(locked.meter.book!.since, "2026-01-01");
  assert.equal(sumOf(locked.meter.book!, "all", TODAY).total, 5);
});

test("a reset leaves nothing, also of what wasn't written down yet", async () => {
  const { meter, use, desk } = stand('{"since":"2025-01-01","lines":[],"titles":{}}');
  use("film", 5);
  desk.torrents = [{ infoHash: "aa", received: 1000, sent: 0 }];
  await meter.reset();
  assert.deepEqual(JSON.parse(desk.file!), { since: TODAY, lines: [], titles: {} });
  await meter.settle();
  assert.equal(sumOf(meter.book!, "all", TODAY).total, 0);
});

test("a removed profile's titles go, its sums stay", async () => {
  const { meter, use, desk } = stand();
  meter.setPlaying(film);
  use("film", 900);
  await meter.settle();
  meter.setPlaying(null);
  await meter.forget("p1");
  use("film", 1);
  await meter.settle();
  await meter.save();
  assert.equal(sumOf(meter.book!, "all", TODAY).total, 901);
  assert.equal(desk.file!.includes("Film A"), false);
  assert.equal(desk.file!.includes("p1"), false);
});

test("the page's own loads count where they give a size, and never twice", () => {
  const load = (name: string, transferSize: number, initiatorType = "img") =>
    ({ name, transferSize, initiatorType }) as unknown as PerformanceEntry;
  takeWindowUses();
  claimUse("film", "https://a.example/1.ts", 1000);
  noteUse("other", "http://127.0.0.1/x", 1000);
  noteLoads(
    [
      load("https://a.example/1.ts", 1200, "xmlhttprequest"),
      load("https://a.example/p.jpg", 300),
      load("https://a.example/hidden.jpg", 0),
      load("http://tauri.localhost/app.js", 5000, "script"),
      load("https://a.example/t.mp4", 40, "video"),
    ],
    false,
  );
  assert.deepEqual(takeWindowUses(), [
    { kind: "film", received: 1000, sent: 0 },
    { kind: "other", received: 300, sent: 0 },
    { kind: "trailer", received: 40, sent: 0 },
  ]);
  assert.deepEqual(takeWindowUses(), []);
});

test("what a request weighs is part of what it fetched, not sent to peers", async () => {
  const { desk, meter } = stand();
  takeWindowUses();
  noteUse("other", "https://a.example/ask", 700, 300);
  desk.native.push({ kind: "other", of: null, received: 50, sent: 20 });
  await meter.settle();
  const sum = sumOf(meter.book!, "today", TODAY);
  assert.deepEqual([sum.received, sum.sent, sum.kinds.other], [1070, 0, 1070]);
});

test("an answer is passed on as it was, and tells how much of it was read", async () => {
  const plain = new Response("twelve bytes", { status: 201, headers: { "x-a": "1" } });
  Object.defineProperty(plain, "url", { value: "https://a.example/x" });
  let came = 0;
  const answer = counted(plain, (bytes) => (came += bytes));
  assert.deepEqual(
    [answer.status, answer.url, answer.headers.get("x-a")],
    [201, "https://a.example/x", "1"],
  );
  const copy = answer.clone();
  assert.equal(copy.url, "https://a.example/x");
  assert.deepEqual([await answer.text(), await copy.text()], ["twelve bytes", "twelve bytes"]);
  assert.equal(came, 12);
  const empty = new Response(null, { status: 204 });
  assert.equal(
    counted(empty, () => {}),
    empty,
  );
});
