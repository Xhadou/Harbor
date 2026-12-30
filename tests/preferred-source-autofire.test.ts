import assert from "node:assert/strict";
import test from "node:test";
import { hookHarness } from "./helpers/hook-harness.ts";
import * as history from "../src/lib/playback-history.ts";

test("late preferred source blocks fast candidates and settlement permits fallback without hanging", () => {
  const played: unknown[] = [];
  const hook = hookHarness(
    "src/views/play-picker/use-auto-fire.ts",
    "useAutoFire",
    {
      "@/lib/torrent/stremio-stream": { engineP2pEligible: () => false },
      "./picker-utils": {
        hasInstantMarker: () => true,
        streamMatchesLangs: () => true,
        torrentFilename: () => "",
      },
      "@/lib/streams/episode-file": { episodeVariantMatch: () => true },
      "@/lib/episode-span": { episodeSpanContains: () => true },
      "@/lib/playback-history": history,
    },
    { window: { setTimeout: () => 1, clearTimeout() {} } },
  );
  const fast = { url: "https://example.test/fast" };
  const args = {
    autoActive: true,
    autoCandidates: [fast],
    resolving: null,
    autoAttemptIdx: 0,
    autoSettleReady: true,
    pipelineDone: false,
    firstResultAt: 0,
    isCached: () => true,
    p2pAutoConsent: false,
    preferredLangs: [],
    hasStrongAddon: false,
    isTorrentioStream: () => false,
    preferredSourceEntry: { addonId: "aio", savedAt: 1 },
    preferredSourceMatched: false,
    addonQuorum: {
      settled: 1,
      total: 2,
      queriedAddonIds: ["fast", "aio"],
      settledAddonIds: ["fast"],
    },
    pipelineStartedAt: 0,
    autoFiredRef: { current: false },
    setAutoSettleReady() {},
    setAutoCancelled() {},
    onPlay: (stream: unknown) => played.push(stream),
  };
  assert.equal(hook.render(args).waitingForPreferredSource, true);
  assert.deepEqual(played, []);
  hook.render({
    ...args,
    addonQuorum: { ...args.addonQuorum, settled: 2, settledAddonIds: ["fast", "aio"] },
  });
  assert.deepEqual(played, [fast]);
  hook.unmount();
});

/** The hook with a clock of its own; `at` moves it, in milliseconds. */
function looking(over: Record<string, unknown> = {}) {
  const played: { stream: any; standsIn: boolean }[] = [];
  let now = 0;
  let timers: { id: number; at: number; run: () => void }[] = [];
  let ids = 0;
  const hook = hookHarness(
    "src/views/play-picker/use-auto-fire.ts",
    "useAutoFire",
    {
      "@/lib/torrent/stremio-stream": { engineP2pEligible: () => false },
      "./picker-utils": {
        hasInstantMarker: () => false,
        streamMatchesLangs: () => true,
        torrentFilename: () => "",
      },
      "@/lib/streams/episode-file": { episodeVariantMatch: () => true },
      "@/lib/episode-span": { episodeSpanContains: () => true },
      "@/lib/playback-history": history,
    },
    {
      performance: { now: () => now },
      window: {
        setTimeout: (run: () => void, ms: number) => {
          timers.push({ id: ++ids, at: now + ms, run });
          return ids;
        },
        clearTimeout: (id: number) => {
          timers = timers.filter((timer) => timer.id !== id);
        },
      },
    },
  );
  const args: Record<string, any> = {
    autoActive: true,
    autoCandidates: [{ url: "https://x.test/2", resolution: "1080p" }],
    resolving: null,
    autoAttemptIdx: 0,
    autoSettleReady: false,
    pipelineDone: false,
    firstResultAt: 0,
    isCached: () => false,
    p2pAutoConsent: false,
    preferredLangs: [],
    hasStrongAddon: false,
    isTorrentioStream: () => false,
    preferredSourceEntry: {
      addonId: "last",
      resolution: "1080p",
      releaseGroup: "flux",
      savedAt: 1,
    },
    preferredSourceMatched: false,
    addonQuorum: {
      settled: 1,
      total: 4,
      queriedAddonIds: ["quick", "b", "c", "last"],
      settledAddonIds: ["quick"],
    },
    pipelineStartedAt: 0,
    autoFiredRef: { current: false },
    setAutoSettleReady: (ready: boolean) => (args.autoSettleReady = ready),
    setAutoCancelled() {},
    onPlay: (stream: unknown, _c: boolean, _p: boolean, _a: boolean, standsIn: boolean) =>
      played.push({ stream, standsIn }),
    ...over,
  };
  let waiting = hook.render(args).waitingForPreferredSource;
  return {
    args,
    played,
    waiting: () => waiting,
    at(ms: number) {
      for (;;) {
        timers.sort((a, b) => a.at - b.at);
        const next = timers[0];
        if (!next || next.at > ms) break;
        timers.shift();
        now = Math.max(now, next.at);
        next.run();
        waiting = hook.render(args).waitingForPreferredSource;
      }
      now = ms;
      waiting = hook.render(args).waitingForPreferredSource;
    },
  };
}

test("the addon of last time is waited for five seconds once another source could start", () => {
  const look = looking();
  look.at(4_900);
  assert.equal(look.waiting(), true);
  assert.deepEqual(look.played, []);
  look.at(5_100);
  assert.equal(look.waiting(), false);
  assert.deepEqual(look.played, [{ stream: look.args.autoCandidates[0], standsIn: true }]);
});

test("a season that keeps to its source gives it ten", () => {
  const look = looking({ preferredSourceLocked: true });
  look.at(9_900);
  assert.equal(look.waiting(), true);
  look.at(10_100);
  assert.equal(look.played.length, 1);
});

test("where nothing else could start it is waited for as long as it takes", () => {
  for (const autoCandidates of [[], [{ infoHash: "a".repeat(40) }]]) {
    const look = looking({ autoCandidates });
    look.at(40_000);
    assert.equal(look.waiting(), true);
    assert.deepEqual(look.played, []);
  }
});

test("the same release from another addon is as good", () => {
  const same = { url: "https://x.test/1", resolution: "1080p", releaseGroupNormalized: "flux" };
  const look = looking({ autoCandidates: [same] });
  assert.equal(look.waiting(), false);
  look.at(1_600);
  assert.deepEqual(look.played, [{ stream: same, standsIn: true }]);
});

test("once the addon has answered, what starts is no stand-in", () => {
  const look = looking();
  look.at(2_000);
  look.args.addonQuorum = {
    ...look.args.addonQuorum,
    settled: 2,
    settledAddonIds: ["quick", "last"],
  };
  look.at(2_010);
  assert.deepEqual(
    look.played.map((p) => p.standsIn),
    [false],
  );
});

test("a stand-in leaves the show its source", () => {
  const kept = new Map<string, string>();
  const old = Object.getOwnPropertyDescriptor(globalThis, "localStorage");
  Object.defineProperty(globalThis, "localStorage", {
    configurable: true,
    value: {
      getItem: (key: string) => kept.get(key) ?? null,
      setItem: (key: string, value: string) => kept.set(key, value),
      removeItem: (key: string) => kept.delete(key),
    },
  });
  try {
    const source = (bingeGroup: string) => ({ addonId: bingeGroup, bingeGroup });
    history.savePlayback("tt1", source("mine"), 1, 1);
    // An installation from before the show's own source was kept apart.
    for (const key of kept.keys()) if (key.includes("online-source")) kept.delete(key);
    history.savePlayback("tt1", { ...source("other"), standsIn: true }, 1, 2);
    assert.equal(history.readPlayback("tt1", 1, 2)?.bingeGroup, "other");
    assert.equal(history.readLastSeriesPlayback("tt1")?.bingeGroup, "mine");
    history.savePlayback("tt1", source("third"), 1, 3);
    assert.equal(history.readLastSeriesPlayback("tt1")?.bingeGroup, "third");
  } finally {
    if (old) Object.defineProperty(globalThis, "localStorage", old);
    else delete (globalThis as any).localStorage;
  }
});
