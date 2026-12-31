// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { JSDOM } from "jsdom";

test("a shared manga or book link opens nothing, other links still open", async () => {
  const dom = new JSDOM("<body></body>", { url: "http://localhost/" });
  Object.assign(globalThis, { window: dom.window, CustomEvent: dom.window.CustomEvent });
  const { emitDeepLinkOpen, onDeepLinkOpen } = await import("../src/lib/deep-link.ts");
  const opened: string[] = [];
  const stop = onDeepLinkOpen(({ type, id }) => opened.push(`${type}:${id}`));
  try {
    for (const type of ["manga", "ebook", "movie", "series", "person"]) {
      emitDeepLinkOpen({ type, id: "x" });
    }
    assert.deepEqual(opened, ["movie:x", "series:x", "person:x"]);
  } finally {
    stop();
  }
});

test("a link opens the same thing under the app's new name", async () => {
  const { isProfileEditUrl, ownLink, parseHarborList, parseHarborOpen } =
    await import("../src/lib/deep-link.ts");
  for (const scheme of ["harbor", "loaf"]) {
    assert.deepEqual(parseHarborOpen(`${scheme}://detail/series/kitsu%3A12`), {
      type: "series",
      id: "kitsu:12",
      videoId: undefined,
    });
    assert.deepEqual(parseHarborList(`${scheme}://list/a/b`), { handle: "a", listId: "b" });
    assert.equal(isProfileEditUrl(`${scheme}://profile`), true);
  }
  assert.equal(ownLink("https://site.example/?a=loaf://x"), "https://site.example/?a=loaf://x");
});
