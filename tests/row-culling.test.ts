import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const css = readFileSync("src/index.css", "utf8");

test("rows out of sight are skipped, and only the lazy-mount wrapper is always drawn", () => {
  assert.match(css, /\n\.harbor-row-shell \{\s*content-visibility: auto;/);
  assert.match(
    css,
    /\nhtml\[data-look="harbor"\] \.harbor-lazy-cull \{\s*content-visibility: visible;/,
  );
  assert.doesNotMatch(css, /\.harbor-row-shell[^{}]*\{\s*content-visibility: visible/);
});
