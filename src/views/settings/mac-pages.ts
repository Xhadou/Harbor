import type { SectionId } from "./shared";

/**
 * macOS Settings pages. A page is a list of tabs, and each tab is one tab of an
 * existing section, so the panels stay as they are: choosing a tab opens that
 * section on that tab. A section's tabs that no page lists are not reachable on
 * a Mac, which is how the rarely used and the non-Mac ones are left out.
 *
 * `tab: null` uses the section as it is: its own tabs if it has any (Trackers).
 * `tab` as a list takes the first the section offers (Account's Stremio tab is
 * Nuvio's when Nuvio is the provider).
 */
export type MacPageTab = {
  label: string;
  section: SectionId;
  tab: string | readonly string[] | null;
};
/** A page's symbol is `SETTINGS_SYMBOLS[id]` (src/chrome/mac/settings-sidebar.ts). */
export type MacPage = { id: string; label: string; tabs: readonly MacPageTab[] };

export const MAC_PAGES: readonly MacPage[] = [
  {
    id: "general",
    label: "General",
    tabs: [
      { label: "Playing", section: "player", tab: "play" },
      { label: "Up next", section: "player", tab: "upnext" },
      { label: "Window", section: "advanced", tab: "system" },
    ],
  },
  {
    id: "account",
    label: "Account",
    tabs: [
      { label: "You", section: "account", tab: "you" },
      { label: "Profiles", section: "account", tab: "profiles" },
      { label: "Stremio", section: "account", tab: ["stremio", "nuvio"] },
      { label: "Provider", section: "account", tab: "provider" },
    ],
  },
  {
    id: "trackers",
    label: "Trackers",
    tabs: [{ label: "Trackers", section: "trackers", tab: null }],
  },
  {
    id: "playback",
    label: "Playback",
    tabs: [
      { label: "Engine", section: "player", tab: "engine" },
      { label: "Sound", section: "player", tab: "audio" },
      { label: "On screen", section: "player", tab: "onscreen" },
      { label: "Skipping", section: "player", tab: "intros" },
      { label: "Trailers", section: "player", tab: "trailers" },
    ],
  },
  {
    id: "languages",
    label: "Languages",
    tabs: [
      { label: "Harbor", section: "language", tab: "app" },
      { label: "Audio", section: "language", tab: "audio" },
      { label: "What you see", section: "language", tab: "discovery" },
    ],
  },
  {
    id: "subtitles",
    label: "Subtitles",
    tabs: [
      { label: "Languages", section: "subtitles", tab: "languages" },
      { label: "Look", section: "subtitles", tab: "look" },
      { label: "Sources", section: "subtitles", tab: "sources" },
      { label: "Sync", section: "subtitles", tab: "sync" },
    ],
  },
  {
    id: "sources",
    label: "Sources",
    tabs: [
      { label: "Services", section: "streaming", tab: "services" },
      { label: "Filters", section: "streaming", tab: "filters" },
      { label: "Sorting", section: "streaming", tab: "sorting" },
      { label: "Picker", section: "streaming", tab: "picker" },
      { label: "Home servers", section: "streaming", tab: "home-servers" },
    ],
  },
  {
    id: "appearance",
    label: "Appearance",
    tabs: [
      { label: "Home", section: "library", tab: "home" },
      { label: "Cards", section: "library", tab: "cards" },
      { label: "Title pages", section: "library", tab: "detail" },
      { label: "Interface", section: "theme", tab: "interface" },
      { label: "Icon", section: "theme", tab: "logo" },
    ],
  },
  {
    id: "shortcuts",
    label: "Shortcuts",
    tabs: [
      { label: "Shortcuts", section: "hotkeys", tab: "keys" },
      { label: "Behavior", section: "hotkeys", tab: "behaviour" },
    ],
  },
  {
    id: "updates",
    label: "Updates & backup",
    tabs: [{ label: "Updates & backup", section: "updates", tab: null }],
  },
  {
    id: "advanced",
    label: "Advanced",
    tabs: [
      { label: "Metadata", section: "library", tab: "providers" },
      { label: "Search", section: "library", tab: "ai" },
      { label: "Privacy", section: "advanced", tab: "privacy" },
      { label: "Repair", section: "advanced", tab: "repair" },
      { label: "About", section: "advanced", tab: "about" },
    ],
  },
];

/**
 * Pages a Mac keeps one row away, behind "More settings", opened as they are.
 * Every section in neither list (TV, Big Picture, controllers, remotes, help
 * pages) is not reachable on a Mac.
 */
export const MAC_MORE_SECTIONS: readonly SectionId[] = [
  "mpv",
  "shaders",
  "anime",
  "p2p",
  "streamFilters",
  "storage",
  "plugins",
  "playerLayout",
  "badges",
  "awardIcons",
  "webhooks",
  "relay",
];

/** The tab id a page tab stands for, given the tabs its section offers now. */
export function macTabId(tab: MacPageTab, offered: readonly string[]): string | null {
  if (tab.tab === null) return null;
  if (typeof tab.tab === "string") return tab.tab;
  return tab.tab.find((id) => offered.includes(id)) ?? tab.tab[0];
}

function tabMatches(tab: MacPageTab, section: SectionId, value: string | null): boolean {
  if (tab.section !== section) return false;
  if (tab.tab === null) return true;
  return typeof tab.tab === "string"
    ? tab.tab === value
    : value !== null && tab.tab.includes(value);
}

export function macPageById(id: string): MacPage | undefined {
  return MAC_PAGES.find((page) => page.id === id);
}

/**
 * The page and tab an open section and tab belong to. A section opened on a tab no
 * page lists (a link that names only the section, before its tab is known) falls
 * to the first page that uses the section.
 */
export function macPageOf(
  section: SectionId,
  value: string | null,
): { page: MacPage; index: number } | null {
  for (const page of MAC_PAGES) {
    const index = page.tabs.findIndex((tab) => tabMatches(tab, section, value));
    if (index >= 0) return { page, index };
  }
  for (const page of MAC_PAGES) {
    const index = page.tabs.findIndex((tab) => tab.section === section);
    if (index >= 0) return { page, index };
  }
  return null;
}

/** Whether a section, and a tab of it, can be reached on a Mac. A null tab means any. */
export function macReachable(section: SectionId, tab?: string | null): boolean {
  if (MAC_MORE_SECTIONS.includes(section)) return true;
  return MAC_PAGES.some((page) =>
    page.tabs.some((entry) =>
      tab == null || entry.tab === null
        ? entry.section === section
        : tabMatches(entry, section, tab),
    ),
  );
}

/**
 * Where a section opened by name (a link elsewhere in the app) should land: the
 * tab of the first page that uses it, when the section's own first tab is one a
 * Mac does not show. Undefined keeps the section's own choice.
 */
export function macLandingTab(section: SectionId, tab?: string): string | undefined {
  if (tab && macReachable(section, tab)) return tab;
  const found = macPageOf(section, null);
  if (!found) return tab;
  const entry = found.page.tabs[found.index];
  return typeof entry.tab === "string" ? entry.tab : (entry.tab?.[0] ?? tab);
}
