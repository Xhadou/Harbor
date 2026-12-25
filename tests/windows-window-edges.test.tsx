// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { JSDOM } from "jsdom";
import * as React from "react";
import { createRoot } from "react-dom/client";

const dom = new JSDOM("<body><div id='root'><button>Close</button></div></body>", {
  url: "http://localhost/",
});
Object.assign(globalThis, {
  window: dom.window,
  document: dom.window.document,
  localStorage: dom.window.localStorage,
  Element: dom.window.Element,
  HTMLElement: dom.window.HTMLElement,
  IS_REACT_ACT_ENVIRONMENT: true,
});
Object.assign(dom.window, { innerWidth: 1000, innerHeight: 600 });
const { edgeAt, useWindowEdges } = await import("../src/chrome/windows/window-edges.ts");

const at = (x: number, y: number, rtl = false) => edgeAt(x, y, 1000, 600, rtl);

test("each edge is 4 px and each corner 10 px", () => {
  assert.equal(at(500, 3), "North");
  assert.equal(at(500, 4), null);
  assert.equal(at(500, 596), "South");
  assert.equal(at(500, 595), null);
  assert.equal(at(3, 300), "West");
  assert.equal(at(4, 300), null);
  assert.equal(at(9, 9), "NorthWest");
  assert.equal(at(990, 9), "NorthEast");
  assert.equal(at(9, 590), "SouthWest");
  assert.equal(at(990, 590), "SouthEast");
  assert.equal(at(10, 10), null);
});

test("the scroll bar's side has 2 px, in either direction of reading", () => {
  assert.equal(at(998, 300), "East");
  assert.equal(at(997, 300), null);
  assert.equal(at(996, 300, true), "East");
  assert.equal(at(1, 300, true), "West");
  assert.equal(at(2, 300, true), null);
});

test("Close and its neighbours keep all but the outermost pixels", () => {
  // 46 by 32 px each, from the right.
  for (const x of [1000 - 23, 1000 - 69, 1000 - 115]) assert.equal(at(x, 16), null);
  assert.equal(at(989, 5), null);
  assert.equal(at(999, 11), "East");
});

test("a press on an edge never reaches the page, and the cursor goes with the pointer", async () => {
  const html = document.documentElement;
  const button = document.querySelector("button")!;
  const heard: string[] = [];
  button.addEventListener("pointerdown", () => heard.push("page"));
  const send = (type: string, clientX: number, init: MouseEventInit = {}) => {
    const event = new dom.window.MouseEvent(type, {
      bubbles: true,
      cancelable: true,
      clientX,
      clientY: 300,
      ...init,
    });
    button.dispatchEvent(event);
    return event.defaultPrevented;
  };
  const Shell = ({ on }: { on: boolean }) => {
    useWindowEdges(on);
    return null;
  };
  const place = document.createElement("div");
  document.body.append(place);
  const root = createRoot(place);
  await React.act(async () => root.render(<Shell on />));

  send("pointermove", 999);
  assert.equal(html.dataset.windowEdge, "ew");
  send("pointermove", 500);
  assert.equal(html.dataset.windowEdge, undefined);
  send("pointermove", 999, { buttons: 1 });
  assert.equal(html.dataset.windowEdge, undefined, "a drag that comes past");
  send("pointermove", 999);
  html.dispatchEvent(new dom.window.MouseEvent("pointerleave"));
  assert.equal(html.dataset.windowEdge, undefined);

  assert.equal(send("pointerdown", 999), true);
  assert.deepEqual(heard, []);
  assert.equal(send("pointerdown", 999, { button: 2 }), false);
  assert.equal(send("pointerdown", 500), false);
  assert.deepEqual(heard, ["page", "page"]);

  send("pointermove", 999);
  await React.act(async () => root.render(<Shell on={false} />));
  assert.equal(html.dataset.windowEdge, undefined, "maximised with the pointer on the edge");
  send("pointermove", 999);
  assert.equal(html.dataset.windowEdge, undefined);
  assert.equal(send("pointerdown", 999), false);
});
