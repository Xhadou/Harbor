import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { JSDOM } from "jsdom";
import * as React from "react";
import * as jsxRuntime from "react/jsx-runtime";
import ts from "typescript";

type QueueFixture = {
  id: string;
  meta: {
    id: string;
    name: string;
    type: "movie" | "series";
    poster?: string;
  };
  episode?: {
    season: number;
    episode: number;
    name?: string;
  };
  addedAt: number;
};

async function renderCard(queue: QueueFixture[], resumeItem: QueueFixture) {
  const dom = new JSDOM("<!doctype html><div id='root'></div>", {
    url: "https://fixture.invalid",
  });

  Object.assign(globalThis, {
    window: dom.window,
    document: dom.window.document,
    Element: dom.window.Element,
    HTMLElement: dom.window.HTMLElement,
    IS_REACT_ACT_ENVIRONMENT: true,
  });

  const empty = () => null;
  const dependencies = {
    react: React,
    "react/jsx-runtime": jsxRuntime,
    "lucide-react": {
      ListVideo: empty,
      Play: empty,
      X: empty,
    },
    "@/hooks/use-start-queue": {
      useStartQueue: () => () => true,
    },
    "@/lib/i18n": {
      useT: () => (key: string) => key,
    },
    "@/lib/queue": {
      useQueue: () => queue,
      useQueueResumeItem: () => resumeItem,
      queueClear: () => {},
    },
    "./queue-continue-card.css": {},
    "./queue-clear-confirm": {
      QueueClearConfirm: empty,
    },
  };

  const output = ts.transpileModule(
    readFileSync("src/components/queue-basket/queue-continue-card.tsx", "utf8"),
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

  await React.act(() => root.render(React.createElement(api.QueueContinueCard)));

  return {
    dom,
    cleanup: async () => {
      await React.act(() => root.unmount());
      dom.window.close();
    },
  };
}

test("the continue card names the show and the episode, and shows only what is still to come", async () => {
  const item = (id: string, episode?: QueueFixture["episode"]): QueueFixture => ({
    id,
    meta: { id, name: id, type: episode ? "series" : "movie", poster: `/${id}.jpg` },
    episode,
    addedAt: 1,
  });
  const current = item("Show", { season: 2, episode: 3, name: "A Long Title" });
  const { cleanup } = await renderCard([item("past"), current, item("next")], current);
  try {
    assert.equal(
      document.querySelector(".queue-continue-card__title")!.textContent,
      "Show · S2 E3",
    );
    assert.deepEqual(
      [...document.querySelectorAll("img")].map((img) => img.getAttribute("src")),
      ["/Show.jpg", "/next.jpg"],
    );
  } finally {
    await cleanup();
  }
});
