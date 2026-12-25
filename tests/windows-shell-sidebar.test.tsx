// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";
import { JSDOM } from "jsdom";
import * as React from "react";
import { createRoot } from "react-dom/client";

const dom = new JSDOM("<html dir='ltr'><body><div id='root'></div></body></html>", {
  url: "http://localhost/",
  pretendToBeVisual: true,
});
Object.assign(globalThis, {
  window: dom.window,
  document: dom.window.document,
  localStorage: dom.window.localStorage,
  CustomEvent: dom.window.CustomEvent,
  getComputedStyle: dom.window.getComputedStyle,
  HTMLElement: dom.window.HTMLElement,
  IS_REACT_ACT_ENVIRONMENT: true,
});
dom.window.matchMedia = (() => ({ matches: true })) as never;

const { NAV_SYMBOLS } = await import("../src/chrome/mac/nav-symbols.ts");
const { SETTINGS_SYMBOLS } = await import("../src/chrome/mac/settings-sidebar.ts");
const { ANIME_SYMBOL, SHELL_ICONS } = await import("../src/chrome/windows/nav-icons.tsx");
const { shellBus } = await import("../src/chrome/windows/shell-bus.ts");
const { isAnotherList, shellGroups } = await import("../src/chrome/windows/shell-groups.ts");
const { startShellPane } = await import("../src/chrome/windows/shell-pane.ts");
const { ShellSidebar } = await import("../src/chrome/windows/shell-sidebar.tsx");
const { ShellBack } = await import("../src/chrome/windows/shell-back.tsx");

const row = (id: string, section: string, extra = {}) => ({
  id,
  title: id.toUpperCase(),
  symbol: "house",
  section,
  active: false,
  gated: false,
  ...extra,
});
const sections = [
  { id: "browse", title: null },
  { id: "library", title: "Library" },
  { id: "more", title: "More" },
];
const sidebar = {
  visible: true,
  collapsed: false,
  sections,
  items: [
    row("addons", "more", { gated: true }),
    row("home", "browse", { active: true }),
    row("calendar", "library", { badge: 3 }),
    row("movies", "browse"),
  ],
  account: { name: "Ana", initials: "AN", color: "#336699" },
  settings: row("settings", "more"),
};
const push = (command: Parameters<typeof shellBus.push>[0], payload: object) =>
  React.act(async () => shellBus.push(command, JSON.stringify(payload)));

test("every page of the app and of Settings has an icon", () => {
  for (const symbol of [
    ...Object.values(NAV_SYMBOLS),
    ...Object.values(SETTINGS_SYMBOLS),
    "gamecontroller",
    "ellipsis.circle",
    "circle",
  ])
    assert.ok(symbol === ANIME_SYMBOL || SHELL_ICONS[symbol], `no icon for ${symbol}`);
});

test("rows go under their headings in the sections' order; an empty one is left out", () => {
  const groups = shellGroups(
    [row("a", "more"), row("b", "browse"), row("c", "elsewhere"), row("d", "browse")],
    sections,
  );
  assert.deepEqual(
    groups.map((group) => [group.section.id, group.rows.map((r) => r.id)]),
    [
      ["browse", ["b", "d"]],
      ["more", ["a"]],
      ["elsewhere", ["c"]],
    ],
  );
  assert.equal(isAnotherList(groups, shellGroups([row("a", "browse")], sections)), false);
  assert.equal(isAnotherList(groups, shellGroups([row("z", "browse")], sections)), true);
  assert.equal(isAnotherList([], groups), false);
});

test("the sidebar shows what the page last asked for, and says what is pressed", async () => {
  shellBus.push("mac_native_sidebar_set", JSON.stringify(sidebar));
  shellBus.push(
    "mac_native_toolbar_set",
    JSON.stringify({ visible: true, canGoBack: true, searchVisible: true }),
  );
  shellBus.push("mac_native_search_set", JSON.stringify({ text: "har" }));
  const heard: Array<[string, unknown]> = [];
  for (const kind of ["sidebar-select", "sidebar-account", "toolbar-back", "search-text"])
    dom.window.addEventListener(`mac-native://${kind}`, (e) =>
      heard.push([kind, (e as CustomEvent).detail]),
    );
  const stop = startShellPane();
  const root = createRoot(dom.window.document.getElementById("root")!);
  await React.act(async () =>
    root.render(
      <>
        <ShellSidebar />
        <ShellBack />
      </>,
    ),
  );
  const page = dom.window.document;
  const pane = page.querySelector<HTMLElement>(".shell-pane")!;
  assert.ok(pane.hasAttribute("data-on-screen"));
  const rows = [...page.querySelectorAll<HTMLElement>(".shell-row")];
  assert.deepEqual(
    rows.map((el) => el.dataset.harborNav),
    ["home", "movies", "calendar", "addons"],
  );
  assert.deepEqual(
    [...page.querySelectorAll("h2")].map((el) => el.textContent),
    ["Library", "More"],
  );
  assert.equal(rows[0].getAttribute("aria-current"), "page");
  assert.equal(rows[1].hasAttribute("aria-current"), false);
  assert.equal(rows[2].querySelector(".shell-row-badge")?.textContent, "3");
  assert.equal(rows[3].querySelector("[role=img]")?.getAttribute("aria-label"), "Locked");
  assert.equal(page.querySelector<HTMLInputElement>("input")?.value, "har");

  rows[1].click();
  page.querySelector<HTMLElement>(".shell-account")!.click();
  page.querySelector<HTMLElement>(".shell-gear")!.click();
  page.querySelector<HTMLElement>("[data-place=back]")!.click();
  assert.deepEqual(
    heard.map(([kind]) => kind),
    ["sidebar-select", "sidebar-account", "sidebar-select", "toolbar-back"],
  );
  assert.deepEqual(heard[0][1], { id: "movies" });
  // Settings opens out of the gear, so it says where that is.
  const gear = heard[2][1] as { id: string; from: object };
  assert.equal(gear.id, "settings");
  assert.deepEqual(Object.keys(gear.from), ["left", "bottom", "width", "height"]);

  await push("mac_native_sidebar_set", { ...sidebar, collapsed: true });
  assert.ok(!pane.hasAttribute("data-on-screen"));
  assert.ok(pane.hasAttribute("inert"));
  assert.ok(page.querySelector("[data-place=toggle]")?.hasAttribute("data-shown"));
  await React.act(async () => root.unmount());
  stop();
});
