import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { fakeFetch, loadProvider } from "./helpers/skip-intro-provider.ts";

const FILM = 7200;

test("TheIntroDB: playback finds the entry prefetch warmed", async () => {
  const net = fakeFetch(() => ({
    status: 200,
    body: {
      intro: [{ start_ms: 60000, end_ms: 150000 }],
      credits: [{ start_ms: 6660000, end_ms: null }],
    },
  }));
  const introdb = loadProvider("src/lib/skip-intro/theintrodb.ts", net.safeFetch);
  await introdb.fetchIntroDbSegments("tt0111161", undefined, 0);
  const segments = await introdb.fetchIntroDbSegments("tt0111161", undefined, FILM);
  assert.equal(net.requests.length, 1, "one request serves prefetch and playback");
  assert.equal(net.requests[0].searchParams.has("duration_ms"), false, "the server ignores it");
  assert.deepEqual(
    segments.map((s: any) => [s.kind, s.startSec, s.endSec]),
    [
      ["intro", 60, 150],
      ["outro", 6660, FILM],
    ],
    "a credits span with no end still runs to the end of the file being played",
  );
});

const results = (lengths: { op: number; ed: number }) => ({
  found: true,
  results: [
    { interval: { startTime: 1, endTime: 90 }, skipType: "op", episodeLength: lengths.op },
    { interval: { startTime: 1280, endTime: 1370 }, skipType: "ed", episodeLength: lengths.ed },
  ],
});

function aniSkip(route: (url: URL) => { status: number; body?: unknown }) {
  const net = fakeFetch(route);
  const aniskip = loadProvider("src/lib/skip-intro/aniskip.ts", net.safeFetch, {
    "@/lib/simkl/activities": { getLocalCache: () => null },
  });
  return { net, aniskip };
}

test("AniSkip: playback takes the prefetched entry when every timing fits the file", async () => {
  const { net, aniskip } = aniSkip(() => ({ status: 200, body: results({ op: 1429, ed: 1435 }) }));
  await aniskip.fetchAniSkipSegments(20, 1, 0);
  const segments = await aniskip.fetchAniSkipSegments(20, 1, 1432);
  assert.equal(net.requests.length, 1);
  assert.equal(net.requests[0].searchParams.get("episodeLength"), "0");
  assert.deepEqual(
    segments.map((s: any) => [s.kind, s.startSec, s.endSec]),
    [
      ["intro", 1, 90],
      ["outro", 1280, 1370],
    ],
  );
});

test("AniSkip: playback asks with its length when a prefetched timing is from another cut", async () => {
  const { net, aniskip } = aniSkip((url) =>
    url.searchParams.get("episodeLength") === "0"
      ? { status: 200, body: results({ op: 1500, ed: 1435 }) }
      : { status: 200, body: results({ op: 1444, ed: 1435 }) },
  );
  await aniskip.fetchAniSkipSegments(21, 1, 0);
  await aniskip.fetchAniSkipSegments(21, 1, 1440);
  assert.deepEqual(
    net.requests.map((u) => u.searchParams.get("episodeLength")),
    ["0", "1440"],
  );
});

test("AniSkip: nothing for the episode at any length needs no second request", async () => {
  const { net, aniskip } = aniSkip(() => ({ status: 404, body: { found: false } }));
  await aniskip.fetchAniSkipSegments(21, 9999, 0);
  assert.deepEqual(await aniskip.fetchAniSkipSegments(21, 9999, 1440), []);
  assert.equal(net.requests.length, 1);
});

test("AniSkip: playback waits for a prefetch still in flight instead of asking twice", async () => {
  const { net, aniskip } = aniSkip(() => ({ status: 200, body: results({ op: 1429, ed: 1435 }) }));
  const prefetch = aniskip.fetchAniSkipSegments(20, 1, 0);
  const playback = aniskip.fetchAniSkipSegments(20, 1, 1432);
  await Promise.all([prefetch, playback]);
  assert.equal(net.requests.length, 1);
});

test("prefetch asks with the ids playback uses", () => {
  const source = readFileSync("src/lib/skip-intro/index.ts", "utf8");
  const prefetch = source.slice(source.indexOf("export function prefetchSegments"));
  assert.match(prefetch, /fetchIntroDbSegments\(introDbId, ep, 0\)/);
  assert.match(prefetch, /fetchAniSkipSegments\(malId, epNum, 0\)/);
  assert.match(prefetch, /fetchAniSkipSegments\(malId, identity\.number, 0\)/);
});
