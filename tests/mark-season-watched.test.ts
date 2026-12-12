import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import type { Meta } from "../src/lib/cinemeta.ts";

type SeasonModule = typeof import("../src/views/detail/series-episodes/use-mark-season.ts");
type Actions = typeof import("../src/lib/media-context-actions.ts");
type Call = { provider: string; value: unknown[] };

const series = { id: "tt123", type: "series", name: "Fixture", poster: "p.jpg" } as Meta;
const episodes = [
  { seasonNumber: 2, episodeNumber: 1, airDate: "2020-01-01" },
  { seasonNumber: 2, episodeNumber: 2, airDate: "2020-01-08" },
  { seasonNumber: 2, episodeNumber: 3, airDate: "2999-01-01" },
] as Parameters<SeasonModule["setSeasonWatched"]>[1];

function load(path: string, mocks: Record<string, unknown>) {
  const output = ts.transpileModule(readFileSync(new URL(path, import.meta.url), "utf8"), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const module = { exports: {} };
  new Function("require", "module", "exports", output)(
    (name: string) => {
      assert.ok(name in mocks, `${path} imports an unexpected module: ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
  );
  return module.exports;
}

// The real setContextWatched runs here; only the storage and provider edges are recorded.
function harness() {
  const calls: Call[] = [];
  const toasts: Array<{ text: string; tone: unknown }> = [];
  const failing = new Set<string>();
  const record =
    (provider: string) =>
    (...value: unknown[]) => {
      calls.push({ provider, value });
    };
  const actionMocks: Record<string, unknown> = {
    "./i18n": {
      t: (key: string, vars?: Record<string, string>) =>
        key.replace(/\{(\w+)\}/g, (_, name: string) => vars?.[name] ?? ""),
    },
    "./cinemeta": { meta: async () => null },
    "./aired": { airedOnly: (eps: unknown[]) => eps },
    "./membership-operations": {
      captureMembershipProfile: () => ({ activeId: "fixture", settingsLinked: false }),
    },
    "./auth": { readActiveStremioAuthKey: () => "fixture-auth" },
    "./stremio": {
      ANIME_CLOUD_ID: /^(kitsu|mal|anilist|anidb):/,
      cloudWriteId: (id: string) => id,
      libraryGetOne: async () => null,
    },
    "./cw-dismiss": { dismissCw: async () => {} },
    "./local-cw": { clearLocalCw: record("clear-local-cw") },
    "./resume": { clearResume: record("clear-resume") },
    "./feed/external-cw": { listExternalCw: () => [], removeExternalCwItem: () => {} },
    "./tracker-status-events": { notifyTrackerStatusChanged: () => {} },
    "./watchlist": {},
    "./movie-watched": {},
    "./watched-flag": { setWatchedFlagAcknowledged: record("flag") },
    "./manual-watched": {
      setManualWatchedManyAcknowledged: record("local-episodes"),
      recordManualWatchedMeta: record("manual-meta"),
    },
    "./playback-history": {},
    "./watch-events": { recordWatchEvent: record("watch-event") },
    "./media-provider-actions": {
      watchedProviderWrites: (_meta: unknown, watched: boolean, options: unknown) =>
        ["Trakt", "Simkl", "PublicMetaDB", "Stremio", "Nuvio"].map((provider) => ({
          provider,
          run: async () => {
            record(`provider:${provider}`)(watched, options);
            if (failing.has(provider)) throw new Error("Fixture failure");
          },
        })),
    },
  };
  const actions = load("../src/lib/media-context-actions.ts", actionMocks) as Actions;
  const season = load("../src/views/detail/series-episodes/use-mark-season.ts", {
    react: { useCallback: (fn: unknown) => fn },
    "@/lib/media-context-actions": actions,
    "@/lib/resume": { clearResume: record("season-clear-resume") },
    "@/lib/i18n": { t: (key: string) => key },
    "@/components/lists/list-toast": {
      emitListToast: (text: string, tone: unknown) => toasts.push({ text, tone }),
    },
    "../helpers": {
      airedOnly: (eps: Array<{ airDate: string }>) => eps.filter((e) => e.airDate < "2100"),
    },
  }) as SeasonModule;
  return { season, calls, toasts, failing };
}

const providers = ["Trakt", "Simkl", "PublicMetaDB", "Stremio", "Nuvio"];
const ep = (season: number, episode: number) => ({ season, episode });

test("marking a season watched goes through the shared watched flow for every provider", async () => {
  const h = harness();
  await h.season.setSeasonWatched(series, episodes, true, "tt999");
  assert.deepEqual(h.calls.find((c) => c.provider === "local-episodes")?.value, [
    "tt123",
    [ep(2, 1), ep(2, 2)],
    true,
  ]);
  assert.ok(h.calls.some((c) => c.provider === "manual-meta"));
  for (const provider of providers) {
    const write = h.calls.find((c) => c.provider === `provider:${provider}`);
    assert.ok(write, `${provider} was not written`);
    const [watched, options] = write.value as [boolean, { episodes: unknown; imdbId?: string }];
    assert.equal(watched, true);
    assert.deepEqual(options.episodes, [ep(2, 1), ep(2, 2)]);
    assert.equal(options.imdbId, "tt999");
  }
  // Marking a season never claims the whole show is watched.
  assert.equal(
    h.calls.some((c) => c.provider === "flag"),
    false,
  );
});

test("unmarking a season sends every episode, clears the watched flag and each saved resume", async () => {
  const h = harness();
  await h.season.setSeasonWatched(series, episodes, false, "tt999");
  assert.deepEqual(h.calls.find((c) => c.provider === "local-episodes")?.value, [
    "tt123",
    [ep(2, 1), ep(2, 2), ep(2, 3)],
    false,
  ]);
  assert.deepEqual(h.calls.find((c) => c.provider === "flag")?.value, ["tt123", false]);
  for (const provider of providers) {
    const write = h.calls.find((c) => c.provider === `provider:${provider}`);
    assert.ok(write, `${provider} was not written`);
    assert.equal((write.value as [boolean])[0], false);
  }
  assert.deepEqual(
    h.calls.filter((c) => c.provider === "season-clear-resume").map((c) => c.value),
    [
      ["tt123", 2, 1],
      ["tt123", 2, 2],
      ["tt123", 2, 3],
    ],
  );
});

test("a season with nothing to mark changes nothing", async () => {
  const h = harness();
  await h.season.setSeasonWatched(series, [], true);
  await h.season.setSeasonWatched(series, [episodes[2]], true);
  assert.deepEqual(h.calls, []);
});

test("a season toggle that cannot be completed toasts the failure and throws nothing", async () => {
  const h = harness();
  await assert.doesNotReject(
    h.season.setSeasonWatched({ ...series, type: "channel" } as unknown as Meta, episodes, true),
  );
  assert.equal(h.toasts.length, 1);
  assert.equal(h.toasts[0].tone, "error");
});

test("a provider that does not confirm the season write is toasted by name", async () => {
  const h = harness();
  h.failing.add("Trakt");
  await h.season.setSeasonWatched(series, episodes, true, "tt999");
  assert.equal(h.toasts.length, 1);
  assert.equal(h.toasts[0].tone, "error");
  assert.match(h.toasts[0].text, /Trakt/);
  assert.match(h.toasts[0].text, /Updated: Harbor/);
});

test("a click during a write on the same title says so instead of being dropped", async () => {
  const h = harness();
  const first = h.season.setSeasonWatched(series, episodes, true);
  const second = h.season.setSeasonWatched(series, episodes, false);
  await Promise.all([first, second]);
  assert.deepEqual(
    h.toasts.map((toast) => toast.text),
    ["This title is already being updated."],
  );
  assert.equal(h.toasts[0].tone, "error");
});

test("a season marked cleanly shows no failure toast", async () => {
  const h = harness();
  await h.season.setSeasonWatched(series, episodes, true);
  assert.deepEqual(h.toasts, []);
});

test("the season toggle no longer talks to providers itself", () => {
  const source = readFileSync(
    new URL("../src/views/detail/series-episodes/use-mark-season.ts", import.meta.url),
    "utf8",
  );
  for (const forbidden of [
    "@/lib/simkl",
    "@/lib/publicmetadb",
    "@/lib/nuvio",
    "@/lib/manual-watched",
  ])
    assert.equal(source.includes(forbidden), false, forbidden);
});
