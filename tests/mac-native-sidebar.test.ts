// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are intentionally outside the browser-only tsconfig.
import test from "node:test";

import { NAV_SYMBOLS } from "../src/chrome/mac/nav-symbols";
import {
  buildNativeSidebar,
  findSidebarTarget,
  profileInitials,
  sidebarVisible,
  menuNavigation,
} from "../src/chrome/mac/sidebar-items";
import { NativeTextEcho } from "../src/chrome/mac/native-text-echo";
import {
  buildSettingsSidebar,
  SETTINGS_SYMBOLS,
  buildSettingsResults,
  settingsPageOf,
  settingsResultOf,
  SETTINGS_SHOW_ALL_ROW,
  withShowAllRow,
} from "../src/chrome/mac/settings-sidebar";
import {
  MAC_MAIN_BAND,
  MAC_MORE_BAND,
  macSettingsBands,
  settingsBands,
} from "../src/views/settings/groups";
import {
  MAC_MORE_SECTIONS,
  MAC_PAGES,
  macLandingTab,
  macPageOf,
  macReachable,
  macTabId,
} from "../src/views/settings/mac-pages";
import { SECTION_TABS } from "../src/views/settings/tab-registry";

const entry = (id: string, primary: boolean, gated = false) => ({
  item: { id, label: `nav.${id}`, view: id },
  primary,
  gated,
});
const t = (key: string) => `T:${key}`;
const opts = { renamed: {}, kid: false, reminderCount: 0, customOrder: false };

test("every nav item has a symbol", () => {
  const source = readFileSync(new URL("../src/chrome/nav-items.tsx", import.meta.url), "utf8");
  const ids = [...source.matchAll(/^\s{4}id: "([a-z]+)",$/gm)].map((m) => m[1]);
  assert.equal(ids.length, 21);
  for (const id of ids) {
    const symbol = (NAV_SYMBOLS as Record<string, string>)[id];
    assert.ok(typeof symbol === "string" && symbol.length > 0, id);
  }
});

test("maps entries into Apple TV-style groups with translated titles", () => {
  const { items, sections } = buildNativeSidebar(
    [entry("home", true), entry("library", false), entry("music", false)],
    "home",
    t,
    opts,
  );
  assert.deepEqual(items, [
    {
      id: "home",
      title: "T:nav.home",
      symbol: "house",
      section: "browse",
      active: true,
      gated: false,
    },
    {
      id: "library",
      title: "T:nav.library",
      symbol: "books.vertical",
      section: "library",
      active: false,
      gated: false,
    },
    {
      id: "music",
      title: "T:nav.music",
      symbol: "music.note",
      section: "more",
      active: false,
      gated: false,
    },
  ]);
  assert.deepEqual(sections, [
    { id: "browse", title: null },
    { id: "library", title: "T:Library" },
    { id: "more", title: "T:More" },
  ]);
});

const harborDefaultOrder = [
  "home",
  "discover",
  "catalogs",
  "plugins",
  "movies",
  "shows",
  "anime",
  "manga",
  "ebook",
  "music",
  "games",
  "live",
  "calendar",
  "library",
  "collections",
  "downloads",
  "addons",
].map((id) => entry(id, false));

test("without a custom order, each group uses the designed order", () => {
  const { items } = buildNativeSidebar(harborDefaultOrder, "home", t, opts);
  const ids = (section: string) => items.filter((i) => i.section === section).map((i) => i.id);
  assert.deepEqual(ids("browse"), ["home", "discover", "movies", "shows", "anime", "live"]);
  assert.deepEqual(ids("library"), ["library", "collections", "downloads", "calendar"]);
  assert.deepEqual(ids("more"), [
    "catalogs",
    "music",
    "games",
    "manga",
    "ebook",
    "addons",
    "plugins",
  ]);
});

test("a custom navigation order is kept inside each group", () => {
  const { items } = buildNativeSidebar(harborDefaultOrder, "home", t, {
    ...opts,
    customOrder: true,
  });
  const ids = (section: string) => items.filter((i) => i.section === section).map((i) => i.id);
  assert.deepEqual(ids("library"), ["calendar", "library", "collections", "downloads"]);
});

test("settings moves to the foot instead of the list", () => {
  const { items, settings } = buildNativeSidebar(
    [entry("home", true), entry("settings", false, true)],
    "settings",
    t,
    opts,
  );
  assert.deepEqual(
    items.map((i) => i.id),
    ["home"],
  );
  assert.equal(settings?.id, "settings");
  assert.equal(settings?.active, true);
  assert.equal(settings?.gated, true);
  assert.equal(buildNativeSidebar([entry("home", true)], "home", t, opts).settings, null);
});

test("rename wins over translation", () => {
  const { items } = buildNativeSidebar([entry("home", true)], "home", t, {
    ...opts,
    renamed: { home: "Start" },
  });
  assert.equal(items[0].title, "Start");
});

test("gated carried through", () => {
  const { items } = buildNativeSidebar([entry("addons", false, true)], "home", t, opts);
  assert.equal(items[0].gated, true);
});

test("calendar badge", () => {
  const withBadge = buildNativeSidebar([entry("calendar", false)], "home", t, {
    ...opts,
    reminderCount: 3,
  }).items;
  assert.equal(withBadge[0].badge, 3);
  const without = buildNativeSidebar([entry("calendar", false)], "home", t, opts).items;
  assert.equal("badge" in without[0], false);
});

test("kid play entry", () => {
  const { items } = buildNativeSidebar([entry("kids", true)], "kids", t, { ...opts, kid: true });
  assert.deepEqual(items.at(-1), {
    id: "kids-play",
    title: "Play",
    symbol: "play.circle",
    section: "browse",
    active: false,
    gated: false,
  });
});

test("initials come from the first letters of a profile name", () => {
  assert.equal(profileInitials("Pratyush"), "PR");
  assert.equal(profileInitials("guest 6988"), "G6");
  assert.equal(profileInitials("  "), "?");
});

test("a selected id resolves to its view and whether a PIN is needed", () => {
  const entries = [entry("home", true), entry("settings", false, true)];
  assert.deepEqual(findSidebarTarget(entries, "settings"), { view: "settings", gated: true });
  assert.deepEqual(findSidebarTarget(entries, "home"), { view: "home", gated: false });
  assert.equal(findSidebarTarget(entries, "nope"), null);
});

test("native sidebar shows where the React sidebar did and in Settings, never over hidden chrome", () => {
  const shown = {
    playerActive: false,
    standaloneLive: false,
    pickerTop: false,
    immersive: false,
    chromeHidden: false,
  };
  assert.equal(sidebarVisible(shown), true);
  for (const key of Object.keys(shown)) {
    assert.equal(sidebarVisible({ ...shown, [key]: true }), false, key);
  }
});

const menuEntries = [
  { item: { id: "home", label: "Home", view: "home" }, primary: true, gated: false },
  { item: { id: "settings", label: "Settings", view: "settings" }, primary: false, gated: true },
];

test("a menu command for a page the sidebar still lists follows that page's gate", () => {
  const open = { locked: false, kid: false };
  assert.equal(menuNavigation(menuEntries, "home", open), "go");
  assert.equal(menuNavigation(menuEntries, "settings", { locked: true, kid: false }), "pin");
});

test("a menu command for a page hidden by the parental lock asks for the PIN", () => {
  assert.equal(menuNavigation(menuEntries, "movies", { locked: true, kid: false }), "pin");
});

test("a menu command for a page a kid profile does not have is ignored", () => {
  assert.equal(menuNavigation(menuEntries, "movies", { locked: false, kid: true }), "ignore");
  assert.equal(menuNavigation(menuEntries, "movies", { locked: true, kid: true }), "ignore");
});

test("a menu command for a page hidden only by preference still opens it", () => {
  assert.equal(menuNavigation(menuEntries, "movies", { locked: false, kid: false }), "go");
});

test("text the native field already reported is not sent back to it", () => {
  const echo = new NativeTextEcho();
  echo.reported("a");
  echo.reported("ab");
  // Effects for both keystrokes run late, in order.
  assert.equal(echo.shouldSend("a"), false);
  assert.equal(echo.shouldSend("ab"), false);
});

test("text Harbor chose itself is sent to the native field once", () => {
  const echo = new NativeTextEcho();
  echo.reported("du");
  assert.equal(echo.shouldSend("du"), false);
  assert.equal(echo.shouldSend("dune part two"), true);
  assert.equal(echo.shouldSend("dune part two"), false);
  assert.equal(echo.shouldSend(""), true);
});

test("Settings lists its pages in the native sidebar, grouped under its headings", () => {
  const bands = [
    { section: "SETUP", sections: ["basics", "account"] },
    { section: "HELP", sections: ["bug"] },
  ];
  const sidebar = buildSettingsSidebar(bands, "account", {
    band: (section) => `B:${section}`,
    page: (id) => `P:${id}`,
  });
  assert.deepEqual(sidebar.sections, [
    { id: "SETUP", title: "B:SETUP" },
    { id: "HELP", title: "B:HELP" },
  ]);
  assert.deepEqual(
    sidebar.items.map((item) => [item.id, item.title, item.section, item.active]),
    [
      ["settings-page:basics", "P:basics", "SETUP", false],
      ["settings-page:account", "P:account", "SETUP", true],
      ["settings-page:bug", "P:bug", "HELP", false],
    ],
  );
});

test("a native sidebar row is told apart from navigation by its prefix", () => {
  assert.equal(settingsPageOf("settings-page:player"), "player");
  assert.equal(settingsPageOf("home"), null);
  assert.equal(settingsPageOf("settings"), null);
});

test("every Settings page has a symbol", () => {
  for (const band of settingsBands()) {
    for (const id of band.sections) assert.ok(SETTINGS_SYMBOLS[id], id);
  }
});

test("macOS Settings starts with its pages and no heading", () => {
  assert.deepEqual(macSettingsBands(false), [
    { section: MAC_MAIN_BAND, sections: MAC_PAGES.map((page) => page.id) },
  ]);
  for (const page of MAC_PAGES) assert.ok(SETTINGS_SYMBOLS[page.id], `${page.id} has no symbol`);
});

test("More settings lists the folded pages once, after the Mac pages", () => {
  const bands = macSettingsBands(true);
  assert.equal(bands[0].section, MAC_MAIN_BAND);
  assert.deepEqual(bands[1], { section: MAC_MORE_BAND, sections: [...MAC_MORE_SECTIONS] });
  const every = settingsBands().flatMap((band) => band.sections as string[]);
  for (const id of MAC_MORE_SECTIONS) assert.ok(every.includes(id), `${id} is not a Settings page`);
});

test("every Mac page tab is a tab its section really has, and none is listed twice", () => {
  const seen = new Set<string>();
  for (const page of MAC_PAGES) {
    for (const tab of page.tabs) {
      const ids = tab.tab === null ? [null] : typeof tab.tab === "string" ? [tab.tab] : tab.tab;
      for (const id of ids) {
        if (id !== null) {
          const known = (SECTION_TABS[tab.section] ?? []).map((entry) => entry.id);
          assert.ok(known.includes(id), `${page.id}: ${tab.section} has no tab ${id}`);
        }
        const key = `${tab.section}:${id}`;
        assert.ok(!seen.has(key), `${key} is on two pages`);
        seen.add(key);
      }
    }
  }
});

test("an open section and tab find their Mac page", () => {
  assert.equal(macPageOf("player", "play")?.page.id, "general");
  assert.equal(macPageOf("player", "engine")?.page.id, "playback");
  assert.equal(macPageOf("account", "nuvio")?.page.id, "account");
  assert.equal(macPageOf("trackers", "simkl")?.page.id, "trackers");
  assert.equal(macPageOf("library", "providers")?.page.id, "advanced");
  // A tab no page lists, or none yet, falls to the first page that uses the section.
  assert.equal(macPageOf("library", null)?.page.id, "appearance");
  assert.equal(macPageOf("tv", null), null);
});

test("a Mac reaches only the listed tabs and the folded pages", () => {
  assert.equal(macReachable("player", "engine"), true);
  assert.equal(macReachable("player", "xray"), false);
  assert.equal(macReachable("player"), true);
  assert.equal(macReachable("shaders", "anime4k"), true);
  assert.equal(macReachable("tv"), false);
  assert.equal(macReachable("basics"), false);
  assert.equal(macReachable("trackers", "letterboxd"), true);
  assert.equal(macLandingTab("advanced", "code"), "system");
  assert.equal(macLandingTab("library"), "home");
  assert.equal(macLandingTab("player", "upnext"), "upnext");
});

test("a page tab with a choice of ids takes the one its section offers", () => {
  const stremio = MAC_PAGES.find((page) => page.id === "account")!.tabs.find(
    (tab) => tab.label === "Stremio",
  )!;
  assert.equal(macTabId(stremio, ["you", "nuvio"]), "nuvio");
  assert.equal(macTabId(stremio, ["you", "stremio"]), "stremio");
  assert.equal(macTabId(stremio, []), "stremio");
});

test("the show-all row sits under the pages and is never the open page", () => {
  const sidebar = withShowAllRow(
    buildSettingsSidebar([{ section: MAC_MAIN_BAND, sections: ["basics"] }], "basics", {
      band: () => null,
      page: (id) => id,
    }),
    "Show all settings",
  );
  assert.deepEqual(sidebar.sections.at(0), { id: MAC_MAIN_BAND, title: null });
  const row = sidebar.items.at(-1);
  assert.equal(row?.title, "Show all settings");
  assert.equal(row?.active, false);
  assert.notEqual(row?.section, MAC_MAIN_BAND);
  assert.equal(settingsPageOf(row?.id ?? ""), SETTINGS_SHOW_ALL_ROW);
});

test("a Settings search lists matching pages, then matching settings, each row numbered", () => {
  const sidebar = buildSettingsResults(
    [{ page: "account", title: "Account" }],
    [
      { page: "account", title: "Profile songs" },
      { page: "player", title: "Sound profile" },
    ],
    { pages: "Pages", options: "Settings" },
  );
  assert.deepEqual(sidebar.sections, [
    { id: "results-pages", title: "Pages" },
    { id: "results-options", title: "Settings" },
  ]);
  assert.deepEqual(
    sidebar.items.map((item) => [item.id, item.title, item.section, item.active]),
    [
      ["settings-page:result:0", "Account", "results-pages", false],
      ["settings-page:result:1", "Profile songs", "results-options", false],
      ["settings-page:result:2", "Sound profile", "results-options", false],
    ],
  );
  // A result carries the symbol of the page it opens.
  assert.equal(sidebar.items[1].symbol, sidebar.items[0].symbol);
  assert.notEqual(sidebar.items[2].symbol, sidebar.items[0].symbol);
});

test("a result row is told apart from a page row and the show-all row", () => {
  assert.equal(settingsResultOf(settingsPageOf("settings-page:result:2") ?? ""), 2);
  assert.equal(settingsResultOf("player"), null);
  assert.equal(settingsResultOf(SETTINGS_SHOW_ALL_ROW), null);
  assert.equal(settingsResultOf("result:x"), null);
  assert.equal(settingsResultOf("result:-1"), null);
});
