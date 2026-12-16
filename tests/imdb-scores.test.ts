import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

function load(world: {
  omdb?: string;
  list?: string;
  service?: number | null;
  addonOnly?: boolean;
}) {
  const asked: string[] = [];
  const score = (value?: string) => (value ? { imdbRating: value } : null);
  const mocks: Record<string, unknown> = {
    "@/lib/metadata-policy": { addonOnlyMetadata: () => world.addonOnly ?? false },
    "./omdb": {
      omdbScores: async () => {
        asked.push("omdb");
        return score(world.omdb);
      },
      omdbScoresForList: async () => {
        asked.push("omdb-list");
        return score(world.list);
      },
      omdbScoresCached: () => score(world.omdb),
    },
    "./harbor-imdb": {
      harborImdbTitle: async () => {
        asked.push("service");
        return world.service ?? null;
      },
      harborImdbTitleCached: () => world.service,
    },
  };
  const source = readFileSync(
    new URL("../src/lib/providers/imdb-scores.ts", import.meta.url),
    "utf8",
  );
  const code = ts.transpileModule(source, {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
  }).outputText;
  const exports: Record<string, any> = {};
  new Function("require", "exports", code)((id: string) => {
    assert.ok(Object.hasOwn(mocks, id), `Unexpected dependency: ${id}`);
    return mocks[id];
  }, exports);
  return { asked, scores: exports };
}

test("OMDb's score is used and the service is not asked", async () => {
  const h = load({ omdb: "8.2", service: 7.0 });
  assert.equal(await h.scores.imdbTitleScore("key", "tt1", "title"), 8.2);
  assert.deepEqual(h.asked, ["omdb"]);
});

test("the service answers only when OMDb has nothing", async () => {
  const h = load({ service: 7.0 });
  assert.equal(await h.scores.imdbTitleScore("key", "tt1", "title"), 7.0);
  assert.deepEqual(h.asked, ["omdb", "service"]);
});

test("posters and lists ask OMDb within its daily reserve", async () => {
  const h = load({ list: "6.5", service: 7.0 });
  assert.equal(await h.scores.imdbTitleScore("key", "tt1"), 6.5);
  assert.deepEqual(h.asked, ["omdb-list"]);
});

test("a cached OMDb score ranks over the service's", () => {
  assert.equal(load({ omdb: "8.2", service: 7.0 }).scores.imdbTitleScoreCached("tt1"), 8.2);
  assert.equal(load({ service: 7.0 }).scores.imdbTitleScoreCached("tt1"), 7.0);
});

test("addon-only metadata asks neither", async () => {
  const h = load({ omdb: "8.2", service: 7.0, addonOnly: true });
  assert.equal(await h.scores.imdbTitleScore("key", "tt1"), null);
  assert.deepEqual(h.asked, []);
});
