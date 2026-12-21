import assert from "node:assert/strict";
import test from "node:test";
import { readFileSync } from "node:fs";
import ts from "typescript";
import * as React from "react";
import * as jsxRuntime from "react/jsx-runtime";
import { createPortal } from "react-dom";
import { JSDOM } from "jsdom";
import { useQueueGesture } from "../src/components/queue-basket/use-queue-gesture.ts";

async function setup(
  extraDependencies: Record<string, unknown> = {},
  more: { history?: unknown[]; shows?: unknown[]; empty?: boolean } = {},
) {
  const dom = new JSDOM("<!doctype html><div id='root'></div>", { url: "https://fixture.invalid" });
  Object.assign(globalThis, {
    window: dom.window,
    document: dom.window.document,
    Element: dom.window.Element,
    HTMLElement: dom.window.HTMLElement,
    IS_REACT_ACT_ENVIRONMENT: true,
    requestAnimationFrame: () => 1,
    cancelAnimationFrame: () => {},
  });
  window.matchMedia = (() => ({ matches: true })) as typeof window.matchMedia;
  const captures = new WeakMap<Element, number>();
  Object.assign(dom.window.HTMLElement.prototype, {
    setPointerCapture(id: number) {
      captures.set(this, id);
    },
    hasPointerCapture(id: number) {
      return captures.get(this) === id;
    },
    releasePointerCapture() {
      captures.delete(this);
    },
    scrollIntoView() {},
  });
  Object.assign(dom.window.HTMLDialogElement.prototype, {
    showModal() {
      this.open = true;
    },
    close() {
      this.open = false;
    },
  });
  let history = more.history ?? [];
  let queue = (more.empty ? [] : ["a", "b", "c"]).map((id) => ({
    id,
    meta: { id, name: id, type: "movie" },
    addedAt: 1,
  }));
  const listeners = new Set<() => void>();
  const removed: string[] = [];
  const notify = () => listeners.forEach((fn) => fn());
  const empty = () => null;
  const dependencies = {
    "./use-queue-gesture": { useQueueGesture },
    react: React,
    "react/jsx-runtime": jsxRuntime,
    "react-dom": { createPortal },
    "lucide-react": { ListVideo: empty, Play: empty, Trash2: empty, X: empty },
    "@/hooks/use-start-queue": { useStartQueue: () => () => false },
    "@/hooks/use-queue-surface": { useQueueSurface: () => true },
    "@/lib/i18n": { useT: () => (key: string) => key },
    "./queue-basket.css": {},
    "./queue-row-art": { QueueRowArt: empty },
    "./queue-history-panel": {
      QueueHistoryPanel: () => React.createElement("p", null, `history ${history.length}`),
    },
    "./queue-shows-panel": { QueueShowsPanel: () => React.createElement("p", null, "shows") },
    "./collapse-row": { collapseRow: (_row: unknown, done: () => void) => done() },
    "@/components/soft-swap": {
      SoftDiv: ({ children }: { children: React.ReactNode }) =>
        React.createElement("div", null, children),
    },
    "@/hooks/use-queue-new-episodes": { useQueueNewEpisodes: () => {} },
    "@/lib/settings": { useSettings: () => ({ settings: { instantPlay: false } }) },
    "@/lib/view": { usePlayerNavigation: () => ({ openPicker: () => {} }) },
    "@/lib/queue": {
      useQueue: () =>
        React.useSyncExternalStore(
          (fn) => {
            listeners.add(fn);
            return () => {
              listeners.delete(fn);
            };
          },
          () => queue,
        ),
      useQueueResumeItem: () => null,
      QUEUE_OPEN_EVENT: "harbor:open-queue",
      useQueueHistory: () => history,
      useQueueShows: () => more.shows ?? [],
      queueHistoryClear: () => {
        history = [];
        notify();
      },
      queueClear: () => {
        queue = [];
        notify();
      },
      queueRemove: (id: string) => {
        removed.push(id);
        queue = queue.filter((item) => item.id !== id);
        notify();
      },
      queueReorder: (ids: string[]) => {
        queue = ids.map((id) => queue.find((item) => item.id === id)!);
        notify();
      },
    },
    "@/lib/soft-leave": { leaveSoftly() {}, useLeaveSoftly() {} },
    ...extraDependencies,
  };
  const output = ts.transpileModule(
    readFileSync("src/components/queue-basket/queue-basket.tsx", "utf8"),
    {
      compilerOptions: {
        module: ts.ModuleKind.CommonJS,
        jsx: ts.JsxEmit.ReactJSX,
        target: ts.ScriptTarget.ES2022,
      },
    },
  ).outputText;
  const api: Record<string, React.ComponentType> = {};
  new Function("require", "exports", output)((name: string) => {
    assert.ok(name in dependencies, `Unexpected dependency: ${name}`);
    return dependencies[name as keyof typeof dependencies];
  }, api);
  const { createRoot } = await import("react-dom/client");
  const root = createRoot(document.getElementById("root")!);
  await React.act(() => root.render(React.createElement(api.QueueBasket)));
  await React.act(() =>
    more.empty
      ? window.dispatchEvent(new dom.window.Event("harbor:open-queue"))
      : document.querySelector<HTMLButtonElement>(".queue-basket-trigger")!.click(),
  );
  const list = document.querySelector("ol") ?? document.createElement("ol");
  const row = () => document.querySelector<HTMLLIElement>("li")!;
  const rect = (top: number, height: number) => ({
    left: 0,
    right: 200,
    top,
    bottom: top + height,
    width: 200,
    height,
    x: 0,
    y: top,
    toJSON() {},
  });
  list.getBoundingClientRect = () => rect(0, 300);
  for (const [index, element] of [...document.querySelectorAll("li")].entries()) {
    element.getBoundingClientRect = () => rect(index * 90, 80);
  }
  const pointer = (
    type: string,
    x: number,
    y: number,
    pointerType = "mouse",
    target: Element = row(),
  ) => {
    const event = new dom.window.Event(type, { bubbles: true, cancelable: true });
    Object.assign(event, {
      pointerId: 1,
      pointerType,
      button: 0,
      isPrimary: true,
      clientX: x,
      clientY: y,
    });
    target.dispatchEvent(event);
    return event;
  };
  const touch = (type: string, x: number, y: number, target: Element = row()) => {
    const event = new dom.window.Event(type, { bubbles: true, cancelable: true });
    const point = { identifier: 7, clientX: x, clientY: y, target };
    Object.assign(event, {
      touches: type === "touchend" || type === "touchcancel" ? [] : [point],
      changedTouches: [point],
    });
    target.dispatchEvent(event);
    return event;
  };
  return {
    dom,
    row,
    list,
    pointer,
    touch,
    removed,
    ids: () => queue.map((item) => item.id),
    cleanup: async () => {
      await React.act(() => root.unmount());
      dom.window.close();
    },
  };
}

test("touch scrolling neither grabs nor removes a queue row", async () => {
  const h = await setup();
  try {
    await React.act(() => {
      h.pointer("pointerdown", 30, 30, "touch");
      h.touch("touchstart", 30, 30);
    });
    assert.equal(document.querySelector(".queue-basket-drag-preview"), null);
    await React.act(() => {
      assert.equal(h.touch("touchmove", 30, 70).defaultPrevented, false);
      h.pointer("pointercancel", 30, 70, "touch");
      h.touch("touchend", 30, 400);
    });
    assert.deepEqual(h.ids(), ["a", "b", "c"]);
    assert.deepEqual(h.removed, []);
    assert.equal(h.row().classList.contains("touch-none"), false);
  } finally {
    await h.cleanup();
  }
});

test("keyboard reordering acts only on a focused row with Alt and retains its focus", async () => {
  const h = await setup();
  try {
    const row = h.row();
    row.focus();
    assert.equal(document.activeElement, row);
    await React.act(() =>
      row.dispatchEvent(
        new h.dom.window.KeyboardEvent("keydown", {
          key: "ArrowDown",
          altKey: true,
          bubbles: true,
          cancelable: true,
        }),
      ),
    );
    assert.deepEqual(h.ids(), ["b", "a", "c"]);
    assert.equal(document.activeElement, row);
    await React.act(() =>
      row.dispatchEvent(
        new h.dom.window.KeyboardEvent("keydown", { key: "ArrowDown", bubbles: true }),
      ),
    );
    assert.deepEqual(h.ids(), ["b", "a", "c"]);
  } finally {
    await h.cleanup();
  }
});

test("mouse dragging waits for movement and reorders the whole row", async () => {
  const h = await setup();
  try {
    await React.act(() => h.pointer("pointerdown", 30, 30));
    assert.equal(document.querySelector(".queue-basket-drag-preview"), null);
    await React.act(() => h.pointer("pointermove", 30, 240));
    assert.ok(document.querySelector(".queue-basket-drag-preview"));
    await React.act(() => h.pointer("pointerup", 30, 240));
    assert.deepEqual(h.ids(), ["b", "c", "a"]);
    assert.deepEqual(h.removed, []);
  } finally {
    await h.cleanup();
  }
});

test("a touch hold enables dragging and explicit outside dropping removes only that item", async (t) => {
  const h = await setup();
  t.mock.timers.enable({ apis: ["setTimeout"] });
  try {
    await React.act(() => h.touch("touchstart", 30, 30));
    await React.act(() => t.mock.timers.tick(350));
    assert.ok(document.querySelector(".queue-basket-drag-preview"));
    await React.act(() => {
      assert.equal(h.touch("touchmove", 30, 400).defaultPrevented, true);
      h.list.dispatchEvent(new h.dom.window.Event("scroll"));
    });
    assert.ok(document.querySelector(".queue-basket-drag-preview"));
    await React.act(() => h.touch("touchend", 30, 400));
    assert.deepEqual(h.removed, ["a"]);
    assert.deepEqual(h.ids(), ["b", "c"]);
  } finally {
    t.mock.timers.reset();
    await h.cleanup();
  }
});

test("canceling an activated touch drag outside never removes an item", async (t) => {
  const h = await setup();
  t.mock.timers.enable({ apis: ["setTimeout"] });
  try {
    await React.act(() => h.touch("touchstart", 30, 30));
    await React.act(() => t.mock.timers.tick(350));
    await React.act(() => {
      h.touch("touchmove", 30, 400);
      h.touch("touchcancel", 30, 400);
      h.touch("touchend", 30, 400);
    });
    assert.deepEqual(h.removed, []);
    assert.deepEqual(h.ids(), ["a", "b", "c"]);
    assert.equal(document.querySelector(".queue-basket-drag-preview"), null);
  } finally {
    t.mock.timers.reset();
    await h.cleanup();
  }
});

test("clearing is confirmed inside the panel before anything is removed", async () => {
  const h = await setup();
  const press = (label: string) =>
    React.act(() =>
      [...document.querySelectorAll("button")]
        .find((button) => button.textContent === label && !button.disabled)!
        .click(),
    );
  try {
    await press("Clear");
    assert.deepEqual(h.ids(), ["a", "b", "c"]);
    await press("Cancel");
    assert.deepEqual(h.ids(), ["a", "b", "c"]);
    await press("Clear");
    await press("Clear");
    assert.deepEqual(h.ids(), []);
  } finally {
    await h.cleanup();
  }
});

const pressButton = (label: string) =>
  React.act(() =>
    [...document.querySelectorAll("button")]
      .find((button) => button.textContent === label && !button.disabled)!
      .click(),
  );

test("finished items and chosen shows have their own lists, there only when they are used", async () => {
  const plain = await setup();
  assert.equal(document.querySelectorAll("[aria-pressed]").length, 0);
  await plain.cleanup();

  const h = await setup({}, { history: [{ id: "h" }], shows: [{ id: "s" }] });
  try {
    await pressButton("Finished");
    assert.match(document.body.textContent!, /history 1/);
    assert.equal(document.querySelector("ol"), null);
    await pressButton("Clear");
    assert.match(document.body.textContent!, /Clear this list\?/);
    await pressButton("Clear");
    assert.match(document.body.textContent!, /history 0/);
    assert.deepEqual(h.ids(), ["a", "b", "c"], "clearing the finished list keeps the queue");
    await pressButton("Shows");
    assert.ok(![...document.querySelectorAll("button")].some((b) => b.textContent === "Clear"));
    await pressButton("Queue");
    assert.equal(document.querySelectorAll("ol li").length, 3);
  } finally {
    await h.cleanup();
  }
});

test("with nothing queued there is no queue button, and the title menu still opens the shows", async () => {
  const h = await setup({}, { empty: true, shows: [{ id: "s" }] });
  try {
    assert.equal(document.querySelector(".queue-basket-trigger"), null);
    assert.equal(document.querySelector("dialog")!.open, true);
    assert.match(document.body.textContent!, /shows/);
  } finally {
    await h.cleanup();
  }
});
