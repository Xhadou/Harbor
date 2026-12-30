import assert from "node:assert/strict";
import test from "node:test";
import { JSDOM } from "jsdom";
import * as react from "react";

const dom = new JSDOM("", { url: "http://localhost/", pretendToBeVisual: true });
for (const name of ["document", "HTMLElement", "Element", "Node", "Event"])
  Reflect.set(globalThis, name, Reflect.get(dom.window, name));
Object.assign(globalThis, { window: dom.window, IS_REACT_ACT_ENVIRONMENT: true });

const { createRoot } = await import("react-dom/client");
const { useLeaving } = await import("../src/views/settings/storage/fold.tsx");

const wait = (ms: number) =>
  react.act(async () => void (await new Promise((done) => setTimeout(done, ms))));
const a = { id: "a" };
const b = { id: "b" };

test("a list made anew on every draw comes to rest, and what was taken away leaves", async () => {
  let draws = 0;
  function List({ rows }: { rows: { id: string }[] }) {
    draws += 1;
    if (draws > 200) throw new Error("drawn without end");
    const held = useLeaving([...rows], (row) => row.id);
    return <p>{held.map((entry) => entry.id + (entry.gone ? "-" : "")).join()}</p>;
  }
  const host = document.body.appendChild(document.createElement("div"));
  const root = createRoot(host);

  await react.act(async () => root.render(<List rows={[a, b]} />));
  await wait(450);
  assert.equal(host.textContent, "a,b");
  const rested = draws;
  await wait(450);
  assert.equal(draws, rested);

  await react.act(async () => root.render(<List rows={[b]} />));
  assert.equal(host.textContent, "a-,b");
  await wait(450);
  assert.equal(host.textContent, "b");
  const after = draws;
  await wait(450);
  assert.equal(draws, after);
  await react.act(async () => root.unmount());
});
