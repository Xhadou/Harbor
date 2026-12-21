import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { JSDOM } from "jsdom";
import * as React from "react";
import * as jsx from "react/jsx-runtime";
import { createRoot } from "react-dom/client";
import ts from "typescript";
import { seasonStepKeys } from "../src/components/season-stepper.tsx";
import { openingEpisode } from "../src/lib/opening-episode.ts";

type Row = { n: number; watched?: boolean; resume?: boolean };
const open = (rows: Row[]) =>
  openingEpisode(rows, {
    number: (r) => r.n,
    isWatched: (r) => !!r.watched,
    isResume: (r) => !!r.resume,
  });

test("a show opens at the episode Play offers, else at the first unwatched one", () => {
  assert.deepEqual(open([{ n: 1, watched: true }, { n: 2 }, { n: 3 }]), { index: 1, episode: 2 });
  assert.deepEqual(open([{ n: 1 }, { n: 2, watched: true }, { n: 3, resume: true }]), {
    index: 2,
    episode: 3,
  });
  assert.deepEqual(open([{ n: 1 }, { n: 2, watched: true, resume: true }]), {
    index: 0,
    episode: 1,
  });
  assert.equal(open([{ n: 1, watched: true }]), null);
});

test("the season buttons skip specials and extras", () => {
  assert.deepEqual(
    seasonStepKeys([{ key: "0" }, { key: "1" }, { key: "film", extra: true }, { key: "2" }]),
    ["1", "2"],
  );
});

function loadHook() {
  const compiled = ts.transpileModule(
    readFileSync("src/views/detail/use-open-at-episode.ts", "utf8"),
    { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } },
  ).outputText;
  const exports: Record<string, any> = {};
  new Function("require", "exports", compiled)(() => React, exports);
  return exports.useOpenAtEpisode;
}

async function page() {
  const dom = new JSDOM("<main></main><div id='app'></div>", { pretendToBeVisual: true });
  Object.assign(globalThis, {
    window: dom.window,
    document: dom.window.document,
    HTMLElement: dom.window.HTMLElement,
    ResizeObserver: class {
      observe() {}
      disconnect() {}
    },
    requestAnimationFrame: (run: () => void) => setTimeout(run, 0),
    cancelAnimationFrame: clearTimeout,
    IS_REACT_ACT_ENVIRONMENT: true,
  });
  const win = dom.window as unknown as { matchMedia: unknown };
  win.matchMedia = () => ({ matches: false });
  const scroller = document.querySelector("main")!;
  scroller.innerHTML = Array.from({ length: 9 }, (_, i) => `<p data-ep="${i + 1}"></p>`).join("");
  scroller.getBoundingClientRect = () => ({ top: 0, height: 100 }) as DOMRect;
  scroller.querySelectorAll("p").forEach((row, i) => {
    row.getBoundingClientRect = () => ({ top: 200 * i, height: 100 }) as DOMRect;
  });
  const scrolls: number[] = [];
  scroller.scrollTo = ((to: ScrollToOptions) => scrolls.push(to.top!)) as never;
  const useOpenAtEpisode = loadHook();
  const root = createRoot(document.getElementById("app")!);
  let beforePick = () => {};
  const ref = { current: scroller };
  const defaults = {
    scrollRef: ref,
    titleId: "tt1",
    listKey: "1",
    target: null as { index: number; episode: number } | null,
    ready: true,
    enabled: true,
    keepPlace: false,
  };
  function Probe(props: typeof defaults) {
    beforePick = useOpenAtEpisode(props);
    return null;
  }
  return {
    scrolls,
    scroller,
    pick: () => beforePick(),
    async show(props: Partial<typeof defaults>) {
      await React.act(async () => {
        root.render(jsx.jsx(Probe, { ...defaults, ...props }));
        await new Promise((r) => setTimeout(r, 5));
      });
      await new Promise((r) => setTimeout(r, 5));
    },
    async close() {
      await React.act(async () => root.unmount());
      dom.window.close();
    },
  };
}

test("the page scrolls once, waits for late watched marks and stays put after a season pick", async () => {
  const p = await page();
  try {
    await p.show({});
    await p.show({ target: { index: 0, episode: 1 } });
    assert.deepEqual(p.scrolls, [], "a new show stays at its top");
    await p.show({ target: { index: 4, episode: 5 } });
    assert.deepEqual(p.scrolls, [800]);
    p.pick();
    await p.show({ listKey: "2", target: { index: 6, episode: 7 } });
    assert.deepEqual(p.scrolls, [800], "a season picked by hand leaves the page alone");
  } finally {
    await p.close();
  }
});

test("the page keeps its place when gone back to, when off, or once the viewer scrolls", async () => {
  for (const props of [{ keepPlace: true }, { enabled: false }]) {
    const p = await page();
    try {
      await p.show({ ...props, target: { index: 4, episode: 5 } });
      assert.deepEqual(p.scrolls, []);
    } finally {
      await p.close();
    }
  }
  const p = await page();
  try {
    await p.show({});
    p.scroller.dispatchEvent(new window.Event("wheel"));
    await p.show({ target: { index: 4, episode: 5 } });
    assert.deepEqual(p.scrolls, []);
  } finally {
    await p.close();
  }
});
