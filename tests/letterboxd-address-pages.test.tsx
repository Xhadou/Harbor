import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import { JSDOM } from "jsdom";
import * as React from "react";
import * as jsxRuntime from "react/jsx-runtime";
import ts from "typescript";

// The settings page and the library tab, with stand-ins for the addon and the app around them.

function compile(path: string, mocks: Record<string, unknown>): any {
  const output = ts.transpileModule(readFileSync(path, "utf8"), {
    compilerOptions: {
      module: ts.ModuleKind.CommonJS,
      jsx: ts.JsxEmit.ReactJSX,
      target: ts.ScriptTarget.ES2022,
    },
  }).outputText;
  const exports = {};
  new Function("require", "exports", output)((name: string) => {
    assert.ok(name in mocks, `unexpected import ${name}`);
    return mocks[name];
  }, exports);
  return exports;
}

// React looks for a DOM when it loads, and types into inputs only if it found one then.
const dom = new JSDOM("<div id='root'></div>", { url: "https://fixture.invalid" });
Object.assign(globalThis, {
  window: dom.window,
  document: dom.window.document,
  HTMLElement: dom.window.HTMLElement,
  IS_REACT_ACT_ENVIRONMENT: true,
});
const { createRoot } = await import("react-dom/client");

function page() {
  document.body.innerHTML = "<div id='root'></div>";
  return createRoot(document.getElementById("root")!);
}

const box = ({ children }: { children?: React.ReactNode }) =>
  React.createElement("div", null, children);
const row = (p: any) =>
  React.createElement("div", null, p.label ?? p.title, p.desc ?? p.description, p.warn, p.children);
const button = (p: any) =>
  React.createElement("button", { onClick: p.onClick, disabled: p.disabled }, p.children);

const common = {
  react: React,
  "react/jsx-runtime": jsxRuntime,
  "@/lib/i18n": { useT: () => (text: string) => text },
};

async function settingsPage({ connected = false, enabled = false } = {}) {
  const opened: string[] = [];
  const installed: string[] = [];
  const removed: unknown[] = [];
  const updates: any[] = [];
  const addons = connected ? [{ transportUrl: "https://stand-in.invalid/manifest.json" }] : [];
  const letterboxd = { enabled, username: "film-fan" };
  const { LetterboxdPanel } = compile("src/views/settings/letterboxd-panel.tsx", {
    ...common,
    "./icons": new Proxy({}, { get: () => () => null }),
    "@/lib/settings": {
      useSettings: () => ({ settings: { letterboxd }, update: (p: any) => updates.push(p) }),
    },
    "@/lib/stremboxd/provider": {
      useLetterboxd: () => ({ isConnected: connected, ready: true, addons }),
    },
    "@/lib/stremboxd/addon": {
      STREMBOXD_SITE: "https://stremboxd.com",
      installStremboxd: async (address: string) => {
        if (address === "bad") throw new Error("That isn't a Stremboxd address.");
        installed.push(address);
      },
      removeStremboxd: async (list: unknown) => void removed.push(list),
    },
    "@/lib/window": { openUrl: (url: string) => opened.push(url) },
    "./shared": { Section: box, ToggleRow: row },
    "./kit": { SettingGroup: box, SettingRow: row },
    "./ui": { SButton: button, SRow: row },
  });
  const root = page();
  await React.act(async () => root.render(React.createElement(LetterboxdPanel)));
  const find = (label: string) =>
    [...document.querySelectorAll("button")].find((b) => b.textContent === label);
  const click = (label: string) => React.act(async () => find(label)!.click());
  const paste = (value: string) =>
    React.act(async () => {
      const input = document.querySelector("input")!;
      const set = Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype, "value")!.set!;
      set.call(input, value);
      input.dispatchEvent(new window.Event("input", { bubbles: true }));
    });
  return {
    text: () => document.body.textContent ?? "",
    find,
    click,
    paste,
    opened,
    installed,
    removed,
    updates,
    addons,
  };
}

const SET_UP_AGAIN = "has to be set up again";

test("not connected: a button to stremboxd.com and a box that installs the address", async () => {
  const p = await settingsPage();
  assert.ok(p.text().includes("stremboxd.com"));
  assert.ok(!p.text().includes(SET_UP_AGAIN));
  await p.click("Open stremboxd.com");
  assert.deepEqual(p.opened, ["https://stremboxd.com"]);
  await p.paste("https://stand-in.invalid/manifest.json");
  await p.click("Add");
  assert.deepEqual(p.installed, ["https://stand-in.invalid/manifest.json"]);
  assert.equal(document.querySelector('input[type="password"]'), null);
});

test("a refused address shows why", async () => {
  const p = await settingsPage();
  await p.paste("bad");
  await p.click("Add");
  assert.ok(p.text().includes("That isn't a Stremboxd address."));
});

test("someone who had it on before is told to set it up again", async () => {
  const p = await settingsPage({ enabled: true });
  assert.ok(p.text().includes(SET_UP_AGAIN));
});

test("connected: says so, offers stremboxd.com and removal, and no box", async () => {
  const p = await settingsPage({ connected: true, enabled: true });
  assert.ok(p.text().includes("Connected"));
  assert.ok(!p.text().includes(SET_UP_AGAIN));
  assert.equal(document.querySelector("input"), null);
  await p.click("Open stremboxd.com");
  assert.deepEqual(p.opened, ["https://stremboxd.com"]);
  await p.click("Remove");
  assert.deepEqual(p.removed, [p.addons]);
  assert.deepEqual(p.updates, [{ letterboxd: { enabled: false, username: "film-fan" } }]);
});

async function libraryTab(films: () => Promise<unknown>) {
  const { LetterboxdTab } = compile("src/views/library/letterboxd-tab.tsx", {
    ...common,
    "@/lib/stremboxd/provider": {
      useLetterboxd: () => ({ isConnected: true, ready: true, addons }),
    },
    "@/lib/stremboxd/addon": { loadLetterboxdWatchlist: films },
    "@/lib/settings": { useSettings: () => ({ settings: {} }) },
    "./shared": {
      applyFilter: (items: unknown[]) => items,
      countByType: () => ({}),
      FilterBar: () => null,
      SortControl: () => null,
      sortedGroups: (items: unknown[]) => items,
      GroupedGrid: ({ groups }: any) =>
        React.createElement("p", null, groups.map((g: any) => g.meta.name).join()),
    },
    "./featured-context": { useReportFeatured: () => {} },
  });
  const root = page();
  await React.act(async () => root.render(React.createElement(LetterboxdTab)));
  return () => document.body.textContent ?? "";
}

const addons = [{ transportUrl: "https://stand-in.invalid/manifest.json" }];

test("the library tab shows the watchlist, or says the address has none", async () => {
  let text = await libraryTab(async () => [{ id: "tt1", name: "One" }]);
  assert.equal(text(), "One");
  text = await libraryTab(async () => null);
  assert.ok(text().includes("This Stremboxd address has no watchlist."), text());
});
