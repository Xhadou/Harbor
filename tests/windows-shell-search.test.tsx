// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { JSDOM } from "jsdom";
import * as React from "react";

const dom = new JSDOM("<body><div id='root'></div></body>", {
  url: "http://localhost/",
  pretendToBeVisual: true,
});
const { window } = dom;
Object.assign(globalThis, {
  window,
  document: window.document,
  localStorage: window.localStorage,
  CustomEvent: window.CustomEvent,
  Event: window.Event,
  Element: window.Element,
  Node: window.Node,
  HTMLElement: window.HTMLElement,
  HTMLInputElement: window.HTMLInputElement,
  HTMLSelectElement: window.HTMLSelectElement,
  HTMLTextAreaElement: window.HTMLTextAreaElement,
  KeyboardEvent: window.KeyboardEvent,
  MutationObserver: window.MutationObserver,
  getComputedStyle: window.getComputedStyle,
  requestAnimationFrame: window.requestAnimationFrame,
  cancelAnimationFrame: window.cancelAnimationFrame,
  IS_REACT_ACT_ENVIRONMENT: true,
});
window.matchMedia = (() => ({ matches: true, addEventListener() {} })) as never;
window.HTMLElement.prototype.scrollIntoView = () => {};
window.HTMLElement.prototype.scrollTo = () => {};
window.scrollTo = () => {};
// jsdom lays nothing out: the field above, the row under it.
window.HTMLElement.prototype.getBoundingClientRect = function (this: HTMLElement) {
  const top = this.matches("[data-shell-search]") ? 0 : 60;
  return new window.DOMRect(10, top, 100, 30) as DOMRect;
};
window.HTMLElement.prototype.getClientRects = function (this: HTMLElement) {
  return [this.getBoundingClientRect()] as never;
};

// Only now: React looks at the document while it loads, to see which events there are.
const { createRoot } = await import("react-dom/client");
const { dispatchTvNav, useKeyboardNavigation } = await import("../src/lib/keyboard-navigation.ts");
const { shellBus } = await import("../src/chrome/windows/shell-bus.ts");
const { ShellSearch } = await import("../src/chrome/windows/shell-search.tsx");

function Page() {
  useKeyboardNavigation({ enabled: true });
  return (
    <>
      <ShellSearch shown />
      <button type="button">Home</button>
    </>
  );
}

async function shown() {
  const heard: string[] = [];
  const hear = (e: Event) => heard.push(e.type.replace("mac-native://", ""));
  const kinds = ["search-begin", "search-key"].map((kind) => `mac-native://${kind}`);
  for (const kind of kinds) window.addEventListener(kind, hear as never);
  const root = createRoot(document.getElementById("root")!);
  await React.act(async () => root.render(<Page />));
  return {
    heard,
    field: document.querySelector<HTMLInputElement>("[data-shell-search]")!,
    row: document.querySelector("button")!,
    done: async () => {
      for (const kind of kinds) window.removeEventListener(kind, hear as never);
      await React.act(async () => root.unmount());
    },
  };
}

test("moving to the search field opens nothing; selecting it does", async () => {
  const { heard, field, row, done } = await shown();
  row.focus();
  await React.act(async () => dispatchTvNav("up"));
  assert.ok(document.activeElement === field);
  assert.deepEqual(heard, []);
  await React.act(async () => dispatchTvNav("select"));
  assert.equal(field.readOnly, false);
  assert.deepEqual(heard, ["search-begin"]);
  await done();
});

test("the arrow keys and Enter do the same", async () => {
  const { heard, field, row, done } = await shown();
  const press = (key: string) =>
    React.act(async () => {
      document.activeElement!.dispatchEvent(
        new window.KeyboardEvent("keydown", { key, bubbles: true, cancelable: true }),
      );
    });
  row.focus();
  await press("ArrowUp");
  assert.ok(document.activeElement === field);
  assert.deepEqual(heard, []);
  await press("Enter");
  assert.deepEqual(heard, ["search-begin"]);
  await done();
});

test("a field focused by the pointer or a shortcut opens search at once", async () => {
  const { heard, field, done } = await shown();
  await React.act(async () => field.focus());
  assert.deepEqual(heard, ["search-begin"]);
  await done();
});

// Escape leaves the field from inside; the page takes the focus away when search closes.
for (const leave of ["Escape", "the page"]) {
  test(`after a search left by ${leave}, moving to the field still opens nothing`, async () => {
    const { heard, field, row, done } = await shown();
    row.focus();
    await React.act(async () => dispatchTvNav("up"));
    await React.act(async () => dispatchTvNav("select"));
    await React.act(async () => {
      if (leave === "Escape")
        field.dispatchEvent(
          new window.KeyboardEvent("keydown", { key: "Escape", bubbles: true, cancelable: true }),
        );
      else shellBus.push("mac_native_search_set", JSON.stringify({ focused: false }));
    });
    assert.ok(document.activeElement !== field);
    heard.length = 0;
    row.focus();
    await React.act(async () => dispatchTvNav("up"));
    assert.ok(document.activeElement === field);
    assert.deepEqual(heard, []);
    await done();
  });
}
