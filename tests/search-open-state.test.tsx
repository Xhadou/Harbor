// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { JSDOM } from "jsdom";
import * as React from "react";
import { createRoot } from "react-dom/client";
import { useSearchOpenState } from "../src/lib/search-open-state.ts";

async function mount(blocked: boolean) {
  const dom = new JSDOM("<div id='root'></div>");
  Object.assign(globalThis, {
    window: dom.window,
    document: dom.window.document,
    IS_REACT_ACT_ENVIRONMENT: true,
  });
  const at: { open: boolean; setOpen: React.Dispatch<React.SetStateAction<boolean>> } = {
    open: false,
    setOpen: () => {},
  };
  function Probe({ blocked }: { blocked: boolean }) {
    [at.open, at.setOpen] = useSearchOpenState(blocked);
    return null;
  }
  const root = createRoot(dom.window.document.getElementById("root")!);
  const render = (b: boolean) => React.act(async () => root.render(<Probe blocked={b} />));
  await render(blocked);
  return {
    at,
    render,
    ask: (v: React.SetStateAction<boolean>) => React.act(async () => at.setOpen(v)),
  };
}

test("search opens and closes when nothing blocks it", async () => {
  const { at, ask } = await mount(false);
  await ask(true);
  assert.equal(at.open, true);
  await ask((o) => !o);
  assert.equal(at.open, false);
});

test("a blocked search ignores every request, and does not open once unblocked", async () => {
  const { at, ask, render } = await mount(true);
  await ask(true);
  assert.equal(at.open, false);
  await ask((o) => !o);
  assert.equal(at.open, false);
  await render(false);
  assert.equal(at.open, false);
});

test("switching to a child's profile shuts a search that was open, for good", async () => {
  const { at, ask, render } = await mount(false);
  await ask(true);
  await render(true);
  assert.equal(at.open, false);
  await render(false);
  assert.equal(at.open, false);
});
