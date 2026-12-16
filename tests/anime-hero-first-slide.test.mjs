import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";

const code = ts.transpileModule(
  readFileSync(new URL("../src/views/anime/hero-build.ts", import.meta.url), "utf8"),
  { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
).outputText;

const settle = () => new Promise((resolve) => setImmediate(resolve));

/** Runs the banner build with `art` answering each title's artwork lookup. */
async function banner(art) {
  const mocks = {
    "@/lib/anime-filter": {
      animeFiltered: () => false,
      enrichAnimeCountry: async (metas) => metas,
    },
    "@/lib/providers/anime-hero-art-static": {
      staticHeroArt: (id) => art[id],
      ensureStaticHeroArt: async () => {},
      peekStaticHeroArt: () => undefined,
    },
    "@/lib/providers/anime-art-cache": { peekAnimeArt: () => undefined, saveAnimeArt() {} },
    "@/lib/anime-backdrop": { resolveHeroArt: async () => ({}) },
  };
  const other = new Proxy({}, { get: () => () => null });
  const mod = { exports: {} };
  new Function("module", "exports", "require", code)(
    mod,
    mod.exports,
    (name) => mocks[name] ?? other,
  );
  const metas = Object.keys(art).map((id) => ({
    id,
    name: id,
    type: "series",
    poster: `${id}-poster.jpg`,
    background: `${id}-poster.jpg`,
  }));
  const shown = [];
  void mod.exports.resolveHeroSlides("", { metas, trending: {} }, {}, (hero) => shown.push(hero));
  await settle();
  await settle();
  await settle();
  return shown;
}

const backgrounds = (hero) => hero?.metas.map((meta) => meta.background);

// Banner pictures are large and their host can be slow: one is fetched first, not all at once.
test("the anime banner opens on its first slide without waiting for the others", async () => {
  const shown = await banner({
    tt1: Promise.resolve({ bg: "tt1-wide.jpg" }),
    tt2: new Promise(() => {}),
  });
  assert.deepEqual(backgrounds(shown[0]), ["tt1-wide.jpg"]);
});
