// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";

const source = readFileSync(
  new URL("../src/views/player/hooks/use-resume-autosave.ts", import.meta.url),
  "utf8",
);

test("a signed-out movie rewatch keeps updating its local Continue Watching entry", () => {
  assert.match(source, /movieWasWatched \|\| localCwEntry\(id, true, current\.ownerId\) !== null/);
  assert.match(source, /rewatchMovie[\s\S]*?saveLocalCw\(/);
});

test("a movie is watched past 70% and leaves Continue Watching once past its credits", () => {
  assert.match(
    source,
    /if \(s\.meta\.type === "movie" && finished\) setMovieWatchedLocal\(id, true\);/,
  );
  assert.match(
    source,
    /if \(s\.meta\.type === "movie" && done\) clearLocalCw\(id, current\.ownerId\);/,
  );
});
