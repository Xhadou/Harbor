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
const { pressesScrollBar, useWindowDrag } = await import("../src/chrome/windows/window-drag.ts");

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

test("a scroll bar is told from the page it lies on", () => {
  const page = document.createElement("div");
  document.body.append(page);
  page.getBoundingClientRect = () => ({ left: 100, right: 500 }) as DOMRect;
  Object.defineProperties(page, {
    clientHeight: { value: 600 },
    scrollHeight: { value: 800, configurable: true },
  });
  page.style.overflowY = "auto";
  assert.equal(pressesScrollBar(page, 493), true);
  assert.equal(pressesScrollBar(page, 480), false);
  assert.equal(pressesScrollBar(page, 107), false);
  page.style.direction = "rtl";
  assert.equal(pressesScrollBar(page, 107), true);
  page.style.direction = "ltr";
  page.style.overflowY = "hidden";
  assert.equal(pressesScrollBar(page, 493), false);
  page.style.overflowY = "auto";
  Object.defineProperty(page, "scrollHeight", { value: 600 });
  assert.equal(pressesScrollBar(page, 493), false);
});

test("dragging the scroll bar of a page that also moves the window only scrolls", async () => {
  const page = document.createElement("div");
  page.setAttribute("data-tauri-drag-region", "");
  page.style.overflowY = "auto";
  page.getBoundingClientRect = () => ({ left: 0, right: 960 }) as DOMRect;
  Object.defineProperties(page, { clientHeight: { value: 600 }, scrollHeight: { value: 800 } });
  document.body.append(page);
  // Tauri listens here, and moves the window when it hears of the press.
  let moves = 0;
  const tauri = () => void moves++;
  document.addEventListener("mousedown", tauri);
  const press = (clientX: number) => {
    const down = new dom.window.MouseEvent("mousedown", {
      bubbles: true,
      cancelable: true,
      clientX,
      clientY: 300,
    });
    page.dispatchEvent(down);
    return down.defaultPrevented;
  };
  assert.equal(press(953), false, "the browser still has to hear of it");
  assert.equal(moves, 0);
  press(500);
  assert.equal(moves, 1);
  document.removeEventListener("mousedown", tauri);
});
