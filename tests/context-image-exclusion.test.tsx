import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import ts from "typescript";
import { JSDOM } from "jsdom";
import * as React from "react";
import * as jsx from "react/jsx-runtime";
import { createRoot } from "react-dom/client";

// Exercise the production components while isolating the third-party WebGL reader from
// these menu contracts.
function load(relative: string, dependencies: Record<string, any>) {
  const output = ts.transpileModule(readFileSync(new URL(relative, import.meta.url), "utf8"), {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      jsx: ts.JsxEmit.ReactJSX,
      target: ts.ScriptTarget.ES2022,
    },
  }).outputText;
  const module = { exports: {} as any };
  new Function("require", "module", "exports", output)(
    (id: string) => {
      assert.ok(id in dependencies, `unmocked boundary ${id}`);
      return dependencies[id];
    },
    module,
    module.exports,
  );
  return module.exports;
}

const icons = new Proxy({}, { get: () => () => null });
const nothing = () => {};
const translate = (key: string) => key;

test("book-view reader pages remain a trusted reader target without image actions or a viewer portal", async () => {
  const dom = new JSDOM("<div id='root'></div>", { url: "http://localhost/" });
  Object.assign(globalThis, {
    window: dom.window,
    document: dom.window.document,
    Node: dom.window.Node,
    Element: dom.window.Element,
    IS_REACT_ACT_ENVIRONMENT: true,
  });
  let targetFactory: any;
  const opened: any[] = [];
  let viewerMounts = 0;
  (window as any).FlipBook = class {
    toggleSound() {}
    dispose() {}
    destroy() {}
  };
  const { BookFlip } = load("../src/views/manga/manga-reader/book-view.tsx", {
    react: React,
    "react/jsx-runtime": jsx,
    "lucide-react": icons,
    "@/lib/context-menu": {
      useContextMenu: () => ({ open: (_event: any, target: any) => opened.push(target) }),
      useContextTarget: (factory: any) => {
        targetFactory = factory;
        return nothing;
      },
    },
    "@/components/context-image-viewer": {
      ContextImageViewer: () => {
        viewerMounts++;
        return null;
      },
    },
    "@/lib/i18n": { useT: () => translate },
    "./flipbook": {
      disposeFlipbook: nothing,
      fitLevel: () => 0,
      guardPageLoaded: nothing,
      hasNativeZoom: () => false,
      nativePan: nothing,
    },
    "./reader-utils": { measureAspect: async () => 1.4 },
  });
  const root = createRoot(document.querySelector("#root")!);
  try {
    await React.act(() =>
      root.render(
        jsx.jsx(BookFlip, {
          pages: ["https://images.example.org/page.png"],
          rtl: false,
          bg: "black",
          resumePage: 0,
          soundEnabled: false,
          onProgress: nothing,
        }),
      ),
    );
    await React.act(() =>
      window.dispatchEvent(
        new dom.window.CustomEvent("r3d-pagechange", {
          detail: { page: "1", name: "harborBook" },
        }),
      ),
    );
    assert.equal(targetFactory().kind, "actions");
    assert.deepEqual(targetFactory().actions(), []);
    const reader = document.querySelector("[tabindex='0']")!;
    await React.act(() =>
      reader.dispatchEvent(
        new dom.window.MouseEvent("contextmenu", {
          bubbles: true,
          cancelable: true,
        }),
      ),
    );
    assert.deepEqual(opened.at(-1).actions(), []);
    assert.equal(viewerMounts, 0);
  } finally {
    await React.act(() => root.unmount());
    dom.window.close();
  }
});
