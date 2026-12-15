import assert from "node:assert/strict";
import test from "node:test";
import { fakeFetch, loadProvider, withClock } from "./helpers/skip-intro-provider.ts";

type Reply = { status: number; body?: unknown; headers?: Record<string, string> };

const ep = { season: 1, episode: 2 };

const providers = [
  {
    name: "TheIntroDB",
    file: "src/lib/skip-intro/theintrodb.ts",
    ask: (m: any, id: string) => m.fetchIntroDbSegments(id, ep, 2700),
    body: { intro: [{ start_ms: 60000, end_ms: 150000 }] },
    extra: {},
  },
  {
    name: "SkipDB",
    file: "src/lib/skip-intro/skipdb.ts",
    ask: (m: any, id: string) => m.fetchSkipDbSegments(id, ep, 2700),
    body: {
      segments: { intro: { start_ms: 60000, end_ms: 150000, match: "exact", confidence: 0.9 } },
    },
    extra: {},
  },
  {
    name: "IntroDB.app",
    file: "src/lib/skip-intro/introdb-app.ts",
    ask: (m: any, id: string) => m.fetchIntroDbAppSegments(id, ep),
    body: { intro: { start_ms: 60000, end_ms: 150000 } },
    extra: {},
  },
  {
    name: "AniSkip",
    file: "src/lib/skip-intro/aniskip.ts",
    ask: (m: any, id: string) => m.fetchAniSkipSegments(Number(id.slice(2)), 1, 1440),
    body: {
      found: true,
      results: [{ interval: { startTime: 60, endTime: 150 }, skipType: "op", episodeLength: 1440 }],
    },
    extra: { "@/lib/simkl/activities": { getLocalCache: () => null } },
  },
];

function load(p: (typeof providers)[number], reply: (url: URL) => Reply) {
  const net = fakeFetch(reply);
  return { net, mod: loadProvider(p.file, net.safeFetch, p.extra) };
}

for (const p of providers) {
  test(`${p.name}: a failure cools only the title that failed`, async () => {
    await withClock(async (advance) => {
      let failing = true;
      const { net, mod } = load(p, () =>
        failing ? { status: 500 } : { status: 200, body: p.body },
      );
      await p.ask(mod, "tt0000001");
      failing = false;
      await p.ask(mod, "tt0000002");
      assert.equal(net.requests.length, 2, "another title is still asked");
      await p.ask(mod, "tt0000001");
      assert.equal(net.requests.length, 2, "the failed title waits out its cooldown");
      advance(61_000);
      await p.ask(mod, "tt0000001");
      assert.equal(net.requests.length, 3, "and is asked again after it");
    });
  });

  test(`${p.name}: an empty answer caused by a failure is not cached`, async () => {
    await withClock(async (advance) => {
      let failing = true;
      const { mod } = load(p, () => (failing ? { status: 503 } : { status: 200, body: p.body }));
      assert.deepEqual(
        await p.ask(mod, "tt0000001"),
        p.name === "SkipDB" ? { segments: [], outOfRange: [] } : [],
      );
      failing = false;
      advance(61_000);
      const answer = await p.ask(mod, "tt0000001");
      const segments = Array.isArray(answer) ? answer : answer.segments;
      assert.equal(segments.length, 1);
    });
  });

  test(`${p.name}: Retry-After sets the cooldown`, async () => {
    await withClock(async (advance) => {
      let failing = true;
      const { net, mod } = load(p, () =>
        failing
          ? { status: 429, headers: { "Retry-After": "300" } }
          : { status: 200, body: p.body },
      );
      await p.ask(mod, "tt0000001");
      failing = false;
      advance(120_000);
      await p.ask(mod, "tt0000001");
      assert.equal(net.requests.length, 1, "still inside Retry-After");
      advance(181_000);
      await p.ask(mod, "tt0000001");
      assert.equal(net.requests.length, 2);
    });
  });

  test(`${p.name}: a 404 is a plain "nothing here" and is cached`, async () => {
    const { net, mod } = load(p, () => ({ status: 404 }));
    await p.ask(mod, "tt0000001");
    await p.ask(mod, "tt0000001");
    assert.equal(net.requests.length, 1);
  });
}
