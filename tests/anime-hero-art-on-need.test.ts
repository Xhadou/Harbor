import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

test("the bundled anime art is left unread until something anime asks for it", () => {
  assert.doesNotMatch(readFileSync("src/App.tsx", "utf8"), /StaticHeroArt/);
  // No launch preload stands behind the cards, so an anime card loads it itself.
  assert.match(
    readFileSync("src/components/tv-card.tsx", "utf8"),
    /if \(!isAnime\) return;[\s\S]*?await ensureStaticHeroArt\(\)/,
  );
});
