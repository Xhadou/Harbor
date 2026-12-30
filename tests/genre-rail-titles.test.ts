import assert from "node:assert/strict";
import test from "node:test";
import { GENRE_TOPICS } from "../src/lib/feed/genre-topics.ts";
import { selectSpotlights } from "../src/lib/feed/genre-spotlights.ts";
import { MOVIE_GENRES, TV_GENRES } from "../src/lib/feed/tags.ts";
import { LANGUAGES, type UiLanguage } from "../src/lib/i18n/languages.ts";
import type { MetaFilter } from "../src/lib/view.tsx";
import { genreRailTitle, RAIL_WORDS } from "../src/views/filter/rail-title.ts";
import { railsForFilter, type StandardRail } from "../src/views/filter/rails-config.ts";

const OTHERS = LANGUAGES.map((l) => l.code).filter((code) => code !== "en");

async function words(lang: UiLanguage) {
  const table = (await import(`../src/lib/i18n/locales/${lang}.ts`)).default as Record<
    string,
    string
  >;
  const t = (key: string, vars: Record<string, string | number> = {}) =>
    Object.entries(vars).reduce(
      (out, [name, value]) => out.split(`{${name}}`).join(String(value)),
      table[key] ?? key,
    );
  return { table, t };
}

// The kinds TMDB has other names for come from a title's own page.
const GENRES: [string, number, "movie" | "tv"][] = [
  ...Object.entries(MOVIE_GENRES).flatMap(([name, id]): [string, number, "movie" | "tv"][] => [
    [name, id, "movie"],
    [name, id, "tv"],
  ]),
  ...Object.entries(TV_GENRES).map(([name, id]): [string, number, "tv"] => [name, id, "tv"]),
  ["Science Fiction", 878, "movie"],
  ["TV Movie", 10770, "movie"],
  ["War & Politics", 10768, "tv"],
  ["Kids", 10762, "tv"],
  ["News", 10763, "tv"],
  ["Reality", 10764, "tv"],
  ["Soap", 10766, "tv"],
  ["Talk", 10767, "tv"],
];

const page = (name: string, id: number, mediaType: "movie" | "tv") =>
  railsForFilter({ kind: "genre", name, id, mediaType } as MetaFilter);
const standard = (name: string, id: number, mediaType: "movie" | "tv") =>
  page(name, id, mediaType).filter((r): r is StandardRail => r.kind === "standard");

test("a genre's page has no English heading in any other language", async () => {
  const english = /\b(Trending|Recent|Highest|Before|Pre|Best|Hidden|Rated|Currently|From|The)\b/;
  for (const lang of OTHERS) {
    const { t } = await words(lang);
    const left = GENRES.flatMap(([name, id, media]) =>
      standard(name, id, media).flatMap((rail) => {
        const said = genreRailTitle(rail, name, t, lang);
        return said === rail.title || said.includes("{") || english.test(said)
          ? [`${rail.title} is ${said}`]
          : [];
      }),
    );
    assert.deepEqual(left, [], lang);
  }
});

test("the genres, the lines under the headings, the topics and the people are in the tables", async () => {
  const rails = GENRES.flatMap(([name, id, media]) => standard(name, id, media));
  const topics = Object.values(GENRE_TOPICS).flat();
  const told = new Set([
    ...RAIL_WORDS,
    ...GENRES.map(([name]) => name),
    ...rails.map((r) => r.kicker),
    ...topics.flatMap((topic) => [topic.title, topic.kicker]),
    ...GENRES.flatMap(([name]) => selectSpotlights(name).map((s) => s.sub)),
  ]);
  for (const lang of OTHERS) {
    const { table } = await words(lang);
    assert.deepEqual(
      [...told].filter((key) => table[key] === undefined),
      [],
      lang,
    );
  }
});

test("a heading names the genre behind what the row is", async () => {
  const { t } = await words("de");
  const said = (name: string, id: number, rail: string) =>
    genreRailTitle(
      standard(name, id, "movie").find((r) => r.id === rail)!,
      name,
      t,
      "de",
    );
  assert.equal(said("Comedy", 35, "decade-90s"), "Aus den 90ern: Komödie");
  assert.equal(said("Comedy", 35, "decade-pre50"), "Vor 1950: Komödie");
  assert.equal(said("Comedy", 35, "japanese"), "Japan: Komödie");
  assert.equal(said("Science Fiction", 878, "decade-50s"), "Aus den 50ern: Science-Fiction");
});

test("in English the headings stay as they come", () => {
  for (const rail of standard("Horror", 27, "movie"))
    assert.equal(
      genreRailTitle(rail, "Horror", (key) => key, "en"),
      rail.title,
    );
});
