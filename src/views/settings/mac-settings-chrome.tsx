import { SoftDiv } from "@/components/soft-swap";
import { useEffect, useLayoutEffect, useRef, useState, type RefObject } from "react";
import {
  buildSettingsResults,
  buildSettingsSidebar,
  publishSettingsNav,
  publishSettingsSearch,
  SETTINGS_SHOW_ALL_ROW,
  settingsResultOf,
  withShowAllRow,
  type SettingsSidebar,
} from "@/chrome/mac/settings-sidebar";
import { pushNativeState } from "@/chrome/mac/native-events";
import { findHotkeyMatch, shouldHandleGlobalKeyboardEvent } from "@/lib/hotkeys";
import { useT } from "@/lib/i18n";
import { isHarborDesktop } from "@/lib/platform";
import { useActiveKid } from "@/lib/profiles";
import { useSettings } from "@/lib/settings";
import { BAND_LABELS, MAC_MAIN_BAND, macSettingsBands } from "./groups";
import {
  MAC_MORE_SECTIONS,
  macPageById,
  macPageOf,
  macReachable,
  macTabId,
  type MacPage,
} from "./mac-pages";
import { useNavSearch } from "./nav";
import { settingsAnchor, type SectionId } from "./shared";
import type { SubTabReg } from "./sub-tabs";

/** How many matching settings the sidebar lists under the matching pages. */
const MAX_OPTION_RESULTS = 12;

const MAC_FIRST_PAGE = macPageById("general")!;

/** Whether the native sidebar, and so its search field, is on screen. */
export function useMacSidebarSearch(): boolean {
  const { settings } = useSettings();
  return isHarborDesktop() && !settings.sidebarCollapsed;
}

const SHOW_ALL_KEY = "harbor.mac.settings.showAll";

function readShowAll(): boolean {
  try {
    return localStorage.getItem(SHOW_ALL_KEY) === "1";
  } catch {
    return false;
  }
}

function writeShowAll(on: boolean): void {
  try {
    if (on) localStorage.setItem(SHOW_ALL_KEY, "1");
    else localStorage.removeItem(SHOW_ALL_KEY);
  } catch {
    // The choice then lasts until Settings is closed.
  }
}

/** The Mac page an open section and tab are shown in; null for a page behind "More settings". */
export function macOpenPage(section: SectionId, tab: string | null): MacPage | null {
  if (MAC_MORE_SECTIONS.includes(section)) return null;
  return macPageOf(section, tab)?.page ?? null;
}

/** A Settings page's name: on macOS, the name of the Mac page the section is shown in. */
export function settingsPageLabel(id: SectionId, own: string, tab: string | null = null): string {
  if (!isHarborDesktop()) return own;
  return macOpenPage(id, tab)?.label ?? own;
}

/**
 * On macOS the Settings pages are listed in the native sidebar, the way System
 * Settings lists its panes. This hands them over while Settings is on screen
 * and takes the clicks back. Renders nothing.
 *
 * The list starts with the main pages and a "Show all settings" row. A page
 * outside them that is opened another way (a link, the search field) brings
 * the full list with it, so the open page is always in the list.
 *
 * The sidebar's search field searches Settings while this is on screen: the
 * list then shows the matching pages and settings, and Return opens the first.
 * The search key goes to that field too (or to Settings' own field when the
 * sidebar is hidden), not to the catalogue search, and Escape leaves it.
 */
export function MacSettingsNav({
  visible,
  active,
  activeTab,
  meta,
  query,
  setQuery,
  onSelect,
  onJump,
  fieldRef,
}: {
  visible: boolean;
  active: SectionId;
  /** The open tab of `active`, which decides which Mac page is open. */
  activeTab: string | null;
  meta: Record<SectionId, { label: string; sub: string }>;
  query: string;
  setQuery: (text: string) => void;
  onSelect: (section: SectionId, tab?: string) => void;
  onJump: (section: SectionId, anchor?: string, tab?: string) => void;
  /** Settings' own search field, shown when the sidebar is not. */
  fieldRef: RefObject<HTMLInputElement | null>;
}) {
  const t = useT();
  const mac = isHarborDesktop();
  const { settings } = useSettings();
  const hotkeys = settings.hotkeys;
  const sidebarSearch = useMacSidebarSearch();
  const [showAll, setShowAll] = useState(readShowAll);
  const kid = useActiveKid() !== null;
  const inMore = MAC_MORE_SECTIONS.includes(active);
  const all = showAll || inMore;
  const openPage = macOpenPage(active, activeTab);

  const searching = mac && visible && sidebarSearch && query.trim() !== "";
  const { matches, optionMatches } = useNavSearch(searching ? query.trim().toLowerCase() : "");
  // A matching section is offered as the Mac page it is shown in, once per page.
  const pageResults = new Map<string, { page: string; title: string; open: () => void }>();
  for (const item of matches ?? []) {
    if (!macReachable(item.id)) continue;
    const page = macOpenPage(item.id, null);
    const id = page?.id ?? item.id;
    if (pageResults.has(id)) continue;
    pageResults.set(id, {
      page: id,
      title: t(page?.label ?? item.label),
      open: () => (page ? openMacPage(page) : onJump(item.id)),
    });
  }
  const results = [
    ...pageResults.values(),
    ...(optionMatches ?? [])
      .filter((option) => macReachable(option.section, option.tab))
      .slice(0, MAX_OPTION_RESULTS)
      .map((option) => ({
        page: macOpenPage(option.section, option.tab ?? null)?.id ?? (option.section as string),
        title: t(option.label),
        open: () =>
          onJump(
            option.section,
            option.anchorTitle ? settingsAnchor(option.anchorTitle) : undefined,
            option.tab,
          ),
      })),
  ];
  const pageCount = pageResults.size;

  // A page opens on its first tab.
  function openMacPage(page: MacPage): void {
    const first = page.tabs[0];
    onSelect(first.section, macTabId(first, []) ?? undefined);
  }

  const select = useRef<(page: string) => void>(() => {});
  select.current = (page) => {
    const result = settingsResultOf(page);
    if (result !== null) {
      results[result]?.open();
      setQuery("");
      return;
    }
    if (page !== SETTINGS_SHOW_ALL_ROW) {
      const macPage = macPageById(page);
      return macPage ? openMacPage(macPage) : onSelect(page as SectionId);
    }
    writeShowAll(!all);
    setShowAll(!all);
    // Hiding the other pages while one of them is open would bring them straight back.
    if (all && inMore) openMacPage(MAC_FIRST_PAGE);
  };

  const searchKey = useRef<(key: string) => void>(() => {});
  searchKey.current = (pressed) => {
    if (pressed === "Escape") {
      setQuery("");
      pushNativeState("mac_native_search_set", { focused: false });
    } else if (pressed === "Enter" && results.length > 0) select.current("result:0");
  };

  // Taken before the window's own listeners (the catalogue search's) hear the key at all.
  useEffect(() => {
    if (!mac || !visible) return;
    const onKey = (event: KeyboardEvent) => {
      if (!shouldHandleGlobalKeyboardEvent(event)) return;
      if (findHotkeyMatch(event, hotkeys ?? {}, "Global") !== "globalSearchFocus") return;
      // A dialog over Settings keeps its keys.
      if (document.querySelector('[role="dialog"]')) return;
      const field = sidebarSearch ? null : fieldRef.current;
      if (!sidebarSearch && !field) return;
      event.preventDefault();
      event.stopPropagation();
      if (field) field.focus();
      else pushNativeState("mac_native_search_set", { focused: true });
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [mac, visible, sidebarSearch, hotkeys, fieldRef]);
  const setQueryRef = useRef(setQuery);
  setQueryRef.current = setQuery;
  const offered = mac && visible && sidebarSearch;
  useEffect(() => {
    if (!offered) return;
    publishSettingsSearch({
      query,
      setQuery: (text) => setQueryRef.current(text),
      key: (pressed) => searchKey.current(pressed),
    });
  }, [offered, query]);
  useEffect(() => {
    if (!offered) return;
    return () => {
      publishSettingsSearch(null);
      // The field goes back to the catalogue search; a half-typed Settings query should not linger.
      setQueryRef.current("");
    };
  }, [offered]);

  const key = !(mac && visible)
    ? ""
    : JSON.stringify(
        searching
          ? buildSettingsResults(results.slice(0, pageCount), results.slice(pageCount), {
              pages: t("Pages"),
              options: t("Settings"),
            })
          : withShowAllRow(
              buildSettingsSidebar(macSettingsBands(all, kid), openPage?.id ?? active, {
                band: (section) =>
                  section === MAC_MAIN_BAND ? null : t(BAND_LABELS[section] ?? section),
                page: (id) => t(macPageById(id)?.label ?? meta[id as SectionId].label),
              }),
              all ? t("Fewer settings") : t("More settings"),
            ),
      );
  useEffect(() => {
    if (!mac) return;
    publishSettingsNav(
      key
        ? {
            ...(JSON.parse(key) as SettingsSidebar),
            select: (page) => select.current(page),
          }
        : null,
    );
  }, [mac, key]);
  useEffect(
    () => () => {
      if (mac) publishSettingsNav(null);
    },
    [mac],
  );
  return null;
}

/**
 * The tabs of the Mac page that is open, as a strip above its content. Each is a
 * tab of some section (see mac-pages.ts); a page made of one section as it is
 * shows that section's own tabs. Other platforms list tabs in the Settings
 * sidebar; on macOS that sidebar is the native one and holds pages only.
 */
export function MacSettingsTabs({
  reg,
  active,
  onOpen,
}: {
  reg: SubTabReg;
  active: SectionId;
  onOpen: (section: SectionId, tab?: string) => void;
}) {
  const t = useT();
  if (!isHarborDesktop()) return null;
  const value = reg?.section === active ? reg.value : null;
  const found = MAC_MORE_SECTIONS.includes(active) ? null : macPageOf(active, value);
  const own = !found || (found.page.tabs.length === 1 && found.page.tabs[0].tab === null);
  if (own) {
    if (!reg || reg.tabs.length < 2) return null;
    return (
      <TabStrip
        label={t("Sections")}
        tabs={reg.tabs.map((tab) => ({ key: tab.id, label: t(tab.label), dot: tab.dot }))}
        selected={reg.value}
        onPick={(key) => reg.onChange(key)}
      />
    );
  }
  const offered = reg?.section === active ? reg.tabs.map((tab) => tab.id) : [];
  const tabs = found.page.tabs;
  if (tabs.length < 2) return null;
  return (
    <TabStrip
      label={t("Sections")}
      tabs={tabs.map((tab, index) => {
        // One place for Stremio or Nuvio: it is called what the section calls the one it shows.
        const shown = Array.isArray(tab.tab)
          ? reg?.tabs.find((own) => own.id === macTabId(tab, offered))
          : undefined;
        return { key: String(index), label: t(shown?.label ?? tab.label) };
      })}
      selected={String(found.index)}
      onPick={(key) => {
        const tab = tabs[Number(key)];
        onOpen(tab.section, macTabId(tab, tab.section === active ? offered : []) ?? undefined);
      }}
    />
  );
}

function TabStrip({
  label,
  tabs,
  selected,
  onPick,
}: {
  label: string;
  tabs: { key: string; label: string; dot?: boolean }[];
  selected: string;
  onPick: (key: string) => void;
}) {
  return (
    <SoftDiv data-arrives="" className="hset-mac-tabs" role="tablist" aria-label={label}>
      {tabs.map((tab) => (
        <button
          key={tab.key}
          type="button"
          role="tab"
          aria-selected={tab.key === selected}
          className="hset-mac-tab"
          onClick={() => onPick(tab.key)}
        >
          {tab.label}
          {tab.dot && <span className="hset-mac-tab-dot" aria-hidden />}
        </button>
      ))}
    </SoftDiv>
  );
}

/**
 * Changing tab swaps the content inside a page that stays mounted, so the
 * page-change cascade never runs for it. This replays the same short rise on
 * the element the returned ref is attached to. macOS only.
 */
export function useMacTabEnter(reg: SubTabReg) {
  const panel = useRef<HTMLDivElement>(null);
  const section = reg?.section;
  const value = reg?.value;
  const last = useRef({ section, value });
  useLayoutEffect(() => {
    const was = last.current;
    last.current = { section, value };
    // A different page already cascades in; a tab appearing for the first time is not a change.
    if (was.section !== section || was.value === undefined || was.value === value) return;
    if (!isHarborDesktop() || window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    panel.current?.animate(
      [
        { opacity: 0, transform: "translateY(6px)" },
        { opacity: 1, transform: "none" },
      ],
      { duration: 220, easing: "cubic-bezier(0.16, 1, 0.3, 1)" },
    );
  }, [section, value]);
  return panel;
}
