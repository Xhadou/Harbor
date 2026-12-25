// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { JSDOM } from "jsdom";
import * as React from "react";
import * as jsxRuntime from "react/jsx-runtime";
import ts from "typescript";

const { window } = new JSDOM("<div id='app'></div><div id='shell'></div>", {
  url: "http://localhost/",
});
Object.assign(globalThis, {
  window,
  document: window.document,
  HTMLElement: window.HTMLElement,
  IS_REACT_ACT_ENVIRONMENT: true,
});
const ReactDOM = await import("react-dom");
const { createRoot } = await import("react-dom/client");
const { bellPlaceStore } = await import("../src/chrome/windows/shell-bell-place.ts");
const backIntercept = await import("../src/lib/back-intercept.ts");
const { ShellFoot } = await import("../src/chrome/windows/shell-foot.tsx");

const nc = {
  authed: true,
  profile: "ana",
  items: [],
  pending: [],
  unread: 0,
  badge: 12,
  loading: false,
  refresh: async () => {},
  markRead: async () => {},
};
let openFromMenu = () => {};

function load(file: string, dependencies: Record<string, unknown>) {
  const { outputText } = ts.transpileModule(
    readFileSync(new URL(`../src/${file}`, import.meta.url), "utf8"),
    {
      compilerOptions: {
        module: ts.ModuleKind.CommonJS,
        jsx: ts.JsxEmit.ReactJSX,
        target: ts.ScriptTarget.ES2022,
      },
    },
  );
  const exports: Record<string, React.ComponentType> = {};
  new Function("require", "exports", outputText)((name: string) => {
    assert.ok(name in dependencies, `Unexpected dependency: ${name}`);
    return dependencies[name];
  }, exports);
  return exports;
}

const shared = { react: React, "react/jsx-runtime": jsxRuntime };
const part = () => null;
let kid: object | null = null;
const { ShellBell } = load("chrome/windows/shell-bell.tsx", {
  ...shared,
  "@/lib/profiles": { useActiveKid: () => kid },
  "./shell-bell-place": { bellPlaceStore },
  "@/components/notification-center/notification-center": load(
    "components/notification-center/notification-center.tsx",
    {
      ...shared,
      "react-dom": ReactDOM,
      "lucide-react": { ArrowLeft: part, Loader2: part, X: part },
      "@/components/soft-swap": { SoftDiv: "div" },
      "@/components/ui-icon": { UiIcon: part },
      "@/lib/back-intercept": backIntercept,
      "@/lib/theme-auth": { currentAuthor: () => null },
      "@/lib/social/open-profile": { requestOpenProfile() {} },
      "@/lib/social/notification-open": {
        subscribeNotificationOpen(open: () => void) {
          openFromMenu = open;
          return () => {};
        },
      },
      "@/lib/social/use-notification-center": { useNotificationCenter: () => nc },
      "@/lib/i18n": { useT: () => (text: string) => text },
      "./notification-rows": { FeedRow: part, NotificationDetail: part, RequestRow: part },
    },
  ),
});

const root = (id: string) => createRoot(window.document.getElementById(id)!);
const app = root("app");
const shell = root("shell");
const bells = () => [
  ...window.document.querySelectorAll<HTMLElement>("button[aria-label='Notifications']"),
];
const settings = {
  id: "settings",
  title: "Settings",
  symbol: "gearshape",
  section: "more",
  active: false,
  gated: false,
};

test("the bell stands beside the gear, once the sidebar is there", async () => {
  await React.act(async () => app.render(<ShellBell />));
  assert.deepEqual(bells(), []);
  await React.act(async () => shell.render(<ShellFoot account={undefined} settings={settings} />));
  const [bell, ...others] = bells();
  assert.equal(others.length, 0);
  assert.equal(bell.textContent, "9+");
  assert.equal(bell.parentElement!.nextElementSibling!.getAttribute("aria-label"), "Settings");
});

test("it opens its panel in the sidebar's corner, and so does the account menu", async () => {
  const panel = () => window.document.querySelector("[role=dialog]");
  for (const open of [() => bells()[0].click(), () => openFromMenu()]) {
    await React.act(async () => open());
    assert.ok(panel()!.classList.contains("shell-notices"));
    await React.act(async () => panel()!.parentElement!.click());
    assert.equal(panel(), null);
  }
  await React.act(async () => bells()[0].click());
  await React.act(async () => assert.ok(backIntercept.consumeBack()));
  assert.equal(panel(), null, "Escape and Back close it");
});

test("a kids profile has no bell", async () => {
  kid = { age: 7 };
  await React.act(async () => app.render(<ShellBell key="kid" />));
  assert.deepEqual(bells(), []);
});
