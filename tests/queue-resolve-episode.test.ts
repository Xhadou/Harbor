import assert from "node:assert/strict";
import test from "node:test";
import { readFileSync } from "node:fs";
import ts from "typescript";
import { selectQueueEpisode } from "../src/lib/queue-episode.ts";

type Provider = { provider: string; watched: Set<string> | null };

const episodes = [1, 2, 3].map((episode) => ({ season: 1, episode }));

function load(providers: Provider[], local: Record<string, boolean> = {}) {
  const dependencies: Record<string, unknown> = {
    "@/lib/context-watched-state": {
      localWatched: (_input: unknown, key: string) => local[key],
      readContextWatchedSnapshot: async () => ({ keys: null, providers }),
    },
    "@/lib/series-episodes": {
      fetchEpisodeList: async () => episodes,
      isAnimeId: () => false,
    },
    "@/lib/resume": { lastPlayedEpisode: () => null },
    "@/lib/local-cw": { localCwEntry: () => null },
    "@/lib/stremio": { episodeFromVideoId: () => null },
    "@/lib/queue-episode": { selectQueueEpisode },
  };
  const output = ts.transpileModule(readFileSync("src/lib/queue-resolve-episode.ts", "utf8"), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const api: Record<string, (options: unknown) => Promise<unknown>> = {};
  new Function("require", "exports", output)((name: string) => dependencies[name], api);
  return () =>
    api.resolveQueueEpisode({
      meta: { id: "kitsu:1", type: "anime", name: "Show" },
      tmdbKey: "",
      privateOnly: false,
      isCurrent: () => true,
    });
}

test("a tracker that cannot be read does not stop an episode from being queued", async () => {
  const resolve = load([{ provider: "AniList", watched: null }]);
  assert.deepEqual(await resolve(), { episode: episodes[0], unchecked: ["AniList"] });
});

test("what the app and the readable trackers know still counts when another one fails", async () => {
  const resolve = load(
    [
      { provider: "AniList", watched: null },
      { provider: "Trakt", watched: new Set(["1:2"]) },
    ],
    { "1:1": true },
  );
  assert.deepEqual(await resolve(), { episode: episodes[2], unchecked: ["AniList"] });
});

test("nothing is reported unchecked when the chosen episode is already known", async () => {
  const resolve = load([{ provider: "AniList", watched: null }], { "1:1": false });
  assert.deepEqual(await resolve(), { episode: episodes[0], unchecked: [] });
});

test("there is no episode to queue when every one is watched", async () => {
  const resolve = load([{ provider: "Trakt", watched: new Set(["1:1", "1:2", "1:3"]) }]);
  assert.equal(await resolve(), null);
});
