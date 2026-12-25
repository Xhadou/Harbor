import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const read = (path) => readFileSync(new URL(`../${path}`, import.meta.url), "utf8");

test("the font Windows is given has every weight, and a plain one to fall back on", () => {
  const css = read("src/index.css");
  const fonts = /WINDOWS_FONTS[^{]*\{([^}]*)\}/.exec(read("src/lib/theme.ts"))[1];
  for (const cut of ["Display", "Text"]) {
    assert.match(
      fonts,
      new RegExp(`'"Harbor Segoe ${cut}", "Segoe UI Variable ${cut}", "Segoe UI"`),
    );
    const face = css.split("@font-face").find((rule) => rule.includes(`"Harbor Segoe ${cut}"`));
    assert.match(face, /font-weight: 100 900;/);
    assert.match(face, new RegExp(`local\\("Segoe UI Variable ${cut}"\\)`));
  }
});
