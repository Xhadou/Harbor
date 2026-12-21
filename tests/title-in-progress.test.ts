import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import { cwFinishedRatio, movieDoneWith } from "../src/lib/stremio";

type Place = { ms: number; t: number; pct?: number };
type Card = { type: string; positionMs: number; durationMs: number; t: number };

function harness() {
  const aliases = new Map<string, string>();
  const watched = new Set<string>();
  const films = new Map<string, Place>();
  const shows = new Map<string, Place & { season: number; episode: number }>();
  const cards = new Map<string, Card>();
  const mocks: Record<string, unknown> = {
    "./local-cw": { localCwEntry: (id: string) => cards.get(id) ?? null },
    "./movie-watched": { isMovieWatchedLocal: (id: string) => watched.has(id) },
    "./providers/tmdb": { tmdbImdbCached: (id: string) => aliases.get(id) ?? null },
    "./resume": {
      readResumeEntry: (id: string) => films.get(id) ?? null,
      lastPlayedEpisode: (id: string) => shows.get(id) ?? null,
    },
    "./stremio": { cwFinishedRatio, movieDoneWith },
    "./watched-threshold": { isAnimeTitle: () => false },
  };
  const output = ts.transpileModule(readFileSync("src/lib/smart-play.ts", "utf8"), {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
  }).outputText;
  const module = { exports: {} as any };
  new Function("require", "module", "exports", output)(
    (name: string) => {
      assert.ok(name in mocks, `unexpected import ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
  );
  return { ...module.exports, aliases, watched, films, shows, cards };
}

const film = { id: "tmdb:movie:7", type: "movie", name: "Film" };
const show = { id: "tmdb:tv:7", type: "series", name: "Show" };
const card = (share: number, t = 1): Card => ({
  type: "movie",
  positionMs: share * 1000,
  durationMs: 1000,
  t,
});
const cloud = (share: number, at: string, flagged = 0) => ({
  _id: "tt7",
  type: "movie",
  state: { timeOffset: share * 1000, duration: 1000, flaggedWatched: flagged, lastWatched: at },
});

test("a film opened by its TMDB id resumes from its IMDb place", () => {
  const h = harness();
  assert.equal(h.titleInProgress(film), false);
  h.cards.set("tt7", card(0.4));
  assert.equal(h.titleInProgress(film), false);
  h.aliases.set(film.id, "tt7");
  assert.equal(h.titleInProgress(film), true);
});

test("a film without a card is known by its saved position", () => {
  const h = harness();
  h.films.set(film.id, { ms: 60_000, t: 1 });
  assert.equal(h.titleInProgress(film), true);
  h.films.set(film.id, { ms: 60_000, t: 1, pct: 0.95 });
  assert.equal(h.titleInProgress(film), false);
});

test("a finished film, or one marked watched early on, plays from the start", () => {
  const h = harness();
  h.cards.set(film.id, card(0.92));
  assert.equal(h.titleInProgress(film), false);
  h.cards.set(film.id, card(0.3));
  h.watched.add(film.id);
  assert.equal(h.titleInProgress(film), false);
  h.cards.set(film.id, card(0.8));
  assert.equal(h.titleInProgress(film), true);
});

test("the latest of the saved places decides", () => {
  const h = harness();
  h.cards.set("tt7", card(0.95, Date.parse("2026-12-10")));
  assert.equal(h.filmInProgress(["tt7"], cloud(0.3, "2026-12-01")), false);
  assert.equal(h.filmInProgress(["tt7"], cloud(0.3, "2026-12-20")), true);
  assert.equal(h.filmInProgress(["tt9"], cloud(0.3, "2026-12-20", 1)), false);
  assert.equal(h.filmInProgress(["tt9"], cloud(0, "2026-12-20")), false);
  assert.equal(h.filmInProgress(["tt9"], null), false);
});

test("a show opened by its TMDB id starts at the episode last played", () => {
  const h = harness();
  assert.deepEqual(h.smartPlayEpisode(show), { season: 1, episode: 1 });
  h.aliases.set(show.id, "tt8");
  h.shows.set("tt8", { ms: 60_000, t: 5, pct: 0.5, season: 2, episode: 4 });
  assert.deepEqual(h.smartPlayEpisode(show), { season: 2, episode: 4 });
  assert.equal(h.titleInProgress(show), true);
  h.shows.set(show.id, { ms: 60_000, t: 9, pct: 0.96, season: 2, episode: 5 });
  assert.deepEqual(h.smartPlayEpisode(show), { season: 2, episode: 5 });
  assert.equal(h.titleInProgress(show), false);
});
