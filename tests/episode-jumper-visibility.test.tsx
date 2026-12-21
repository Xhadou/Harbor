import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import { JSDOM } from "jsdom";
import * as React from "react";
import * as jsx from "react/jsx-runtime";
import { createRoot } from "react-dom/client";
import { createPortal } from "react-dom";

function moduleFrom(path: string, dependencies: Record<string, unknown>) {
  const source = readFileSync(path, "utf8");
  const compiled = ts.transpileModule(source, {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      target: ts.ScriptTarget.ES2022,
      jsx: ts.JsxEmit.ReactJSX,
      esModuleInterop: true,
    },
  }).outputText;
  const exports: Record<string, any> = {};
  new Function("require", "exports", compiled)((id: string) => {
    if (id in dependencies) return dependencies[id];
    throw new Error("Unexpected dependency: " + id);
  }, exports);
  return exports;
}

function environment() {
  const dom = new JSDOM("<main id='app'></main>", {
    url: "http://localhost:1420/",
    pretendToBeVisual: true,
  });
  // React uses legacy input-event hooks when the test DOM is installed after imports.
  Object.assign(dom.window.HTMLElement.prototype, {
    attachEvent() {},
    detachEvent() {},
  });
  Object.assign(globalThis, {
    window: dom.window,
    document: dom.window.document,
    HTMLElement: dom.window.HTMLElement,
    IS_REACT_ACT_ENVIRONMENT: true,
  });
  const root = createRoot(document.getElementById("app")!);
  return {
    root,
    async dispose() {
      await React.act(async () => root.unmount());
      dom.window.close();
    },
  };
}

test("episode jumper follows active details view and never portals over playback", async () => {
  const env = environment();
  const view = { topKind: "meta", player: null as null | object };
  const revealed: number[] = [];
  const exports = moduleFrom("src/components/episode-jumper.tsx", {
    react: React,
    "react/jsx-runtime": jsx,
    "react-dom": { createPortal },
    "@/components/soft-swap": { SoftDiv: "div" },
    "lucide-react": { Hash: () => null },
    "@/lib/episode-scroll": { scrollToDataEp: () => {} },
    "@/lib/i18n": { useT: () => (key: string) => key },
    "@/lib/view": { useView: () => view },
  });
  const Jumper = exports.EpisodeJumper as React.ComponentType<{
    scrollRef: React.RefObject<HTMLElement | null>;
    totalEpisodes: number;
    onReveal?: (n: number) => void;
  }>;
  const scrollRef = { current: document.createElement("section") };
  const render = async (totalEpisodes: number) => {
    await React.act(async () => {
      env.root.render(
        jsx.jsx(Jumper, {
          scrollRef,
          totalEpisodes,
          onReveal: (n: number) => revealed.push(n),
        }),
      );
    });
  };
  const button = () =>
    document.querySelector<HTMLButtonElement>('button[aria-label="Jump to episode"]');
  try {
    await render(25);
    assert.ok(button(), "jump shortcut is visible on a long active episode list");
    await React.act(async () => button()!.click());
    assert.ok(document.querySelector('input[type="number"]'), "popover opens normally");

    view.player = { url: "test" };
    await render(25);
    assert.equal(button(), null, "player hides the global portal immediately");
    assert.equal(document.querySelector('input[type="number"]'), null);

    view.player = null;
    view.topKind = "player";
    await render(25);
    assert.equal(button(), null, "player route hides the button");

    view.topKind = "settings";
    await render(25);
    assert.equal(button(), null, "settings should not inherit background details UI");

    view.topKind = "meta";
    await render(25);
    assert.ok(button(), "button reappears after returning to details");
    assert.equal(
      document.querySelector('input[type="number"]'),
      null,
      "popover stays closed after returning",
    );

    await render(11);
    assert.equal(button(), null, "short episode lists do not need the jumper");
    await render(12);
    assert.ok(button(), "12 episodes meet the existing visibility threshold");
    assert.deepEqual(revealed, []);
  } finally {
    await env.dispose();
  }
});
