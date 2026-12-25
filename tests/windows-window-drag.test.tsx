// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { JSDOM } from "jsdom";
import * as React from "react";
import { createRoot } from "react-dom/client";
import { createPortal } from "react-dom";

const dom = new JSDOM("<body><div id='root'></div><div id='shell'></div></body>", {
  url: "http://localhost/",
});
Object.assign(globalThis, {
  window: dom.window,
  document: dom.window.document,
  localStorage: dom.window.localStorage,
  Element: dom.window.Element,
  HTMLElement: dom.window.HTMLElement,
  getComputedStyle: dom.window.getComputedStyle.bind(dom.window),
  IS_REACT_ACT_ENVIRONMENT: true,
});
const { useWindowDrag } = await import("../src/chrome/windows/window-drag.ts");

test("taking hold of the window's top edge leaves an open dialog open", async () => {
  const heard: string[] = [];
  const App = () => (
    <div id="page" onMouseDown={() => heard.push("page")}>
      {createPortal(
        <div id="backdrop" onMouseDown={() => heard.push("backdrop")} />,
        document.body,
      )}
    </div>
  );
  const Shell = () => {
    useWindowDrag(true);
    return null;
  };
  await React.act(async () => {
    createRoot(document.getElementById("root")!).render(<App />);
    createRoot(document.getElementById("shell")!).render(<Shell />);
  });
  const press = (id: string, clientY: number) => {
    heard.length = 0;
    document
      .getElementById(id)!
      .dispatchEvent(new dom.window.MouseEvent("mousedown", { bubbles: true, clientY }));
    return heard[0] ?? null;
  };
  assert.equal(press("backdrop", 10), null);
  assert.equal(press("backdrop", 200), "backdrop");
  // A menu open on the page still closes.
  assert.equal(press("page", 10), "page");
});
