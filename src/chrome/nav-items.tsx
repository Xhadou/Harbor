import type { ReactNode } from "react";
import { useSportsEnabled } from "@/lib/sports/enabled";
import { usePluginCataloguesAvailable } from "@/lib/streams/plugins/available";
import { useInstallFeatures } from "@/lib/features/install";
import { NavGlyph, type NavGlyphName } from "@/components/icons/nav-glyph";
import { useReducedMotion } from "@/lib/use-reduced-motion";
import { useSettings } from "@/lib/settings";
import { useUnseenReminderCount } from "@/lib/reminders";
import { DiscoverIcon } from "@/components/icons/discover-icon";
import { SportsNavIcon } from "@/components/icons/sports-nav-icon";
import { CalendarIcon } from "@/components/icons/calendar-icon";
import { DownloadsNavIcon } from "@/chrome/downloads-nav-icon";
import type { LockableTab } from "@/lib/parental";
import type { View } from "@/lib/view";
import { customizeNavigation } from "./navigation-policy";

function NavigationIcon({
  name,
  active,
  hovered,
}: {
  name: NavGlyphName;
  active: boolean;
  hovered?: boolean;
}) {
  const { settings } = useSettings();
  const reduced = useReducedMotion();
  const motion = settings.navIconAnimations && !reduced;
  if (name === "explore") return <DiscoverIcon active={motion && !!hovered} />;

  return (
    <span
      className="inline-flex"
      style={
        motion
          ? {
              transform: hovered ? "translateY(-1px) scale(1.1)" : "none",
              transition: "transform 160ms cubic-bezier(.2,.8,.2,1)",
            }
          : undefined
      }
    >
      {name === "calendar" ? (
        <CalendarNavIcon active={active} />
      ) : name === "download" ? (
        <DownloadsNavIcon active={active} />
      ) : (
        <NavGlyph name={name} className="h-[26px] w-[26px] p-[2px]" />
      )}
    </span>
  );
}

function navigationIcon(name: NavGlyphName): NavItem["render"] {
  return (active, hovered) => <NavigationIcon name={name} active={active} hovered={hovered} />;
}

function CalendarNavIcon({ active }: { active: boolean }) {
  const unseen = useUnseenReminderCount();
  return (
    <span className="relative inline-flex">
      <CalendarIcon active={active} />
      {unseen > 0 && (
        <span className="pointer-events-none absolute -end-0.5 -top-0.5 flex h-3.5 min-w-3.5 items-center justify-center rounded-full bg-danger px-0.5 text-[9px] font-bold leading-none text-white">
          {unseen > 9 ? "9+" : unseen}
        </span>
      )}
    </span>
  );
}

export type NavItemId =
  | "home"
  | "discover"
  | "catalogs"
  | "plugins"
  | "movies"
  | "shows"
  | "kids"
  | "anime"
  | "live"
  | "sports"
  | "vod"
  | "calendar"
  | "library"
  | "collections"
  | "downloads"
  | "addons"
  | "settings";

export type NavItem = {
  id: NavItemId;
  label: string;
  render: (active: boolean, hovered?: boolean) => ReactNode;
  view: View;
  hideKey?: "anime" | "sports";
  parentalKey?: LockableTab;
  pinGated?: boolean;
};

export type NavCustomization = {
  order: string[];
  hidden: string[];
  renamed: Record<string, string>;
};

const NAV_ITEMS_ALL: NavItem[] = [
  {
    id: "home",
    label: "nav.home",
    render: navigationIcon("home"),
    view: "home",
  },
  {
    id: "discover",
    label: "nav.discover",
    render: navigationIcon("explore"),
    view: "discover",
    parentalKey: "discover",
  },
  {
    id: "catalogs",
    label: "nav.catalogs",
    render: navigationIcon("catalogs"),
    view: "catalogs",
    parentalKey: "discover",
  },
  {
    id: "plugins",
    label: "nav.plugins",
    render: navigationIcon("plugins"),
    view: "plugins",
  },
  {
    id: "movies",
    label: "nav.movies",
    render: navigationIcon("movies"),
    view: "movies",
    parentalKey: "movies",
  },
  {
    id: "shows",
    label: "nav.shows",
    render: navigationIcon("tv"),
    view: "shows",
    parentalKey: "shows",
  },
  {
    id: "kids",
    label: "nav.kids",
    render: navigationIcon("kids"),
    view: "kids",
  },
  {
    id: "anime",
    label: "nav.anime",
    render: navigationIcon("anime"),
    view: "anime",
    parentalKey: "anime",
  },
  {
    id: "live",
    label: "nav.live",
    render: navigationIcon("livetv"),
    view: "live",
    parentalKey: "liveTv",
  },
  {
    id: "sports",
    label: "nav.sports",
    render: (active, hovered) => <SportsNavIcon active={active} hovered={hovered} />,
    view: "sports",
    hideKey: "sports",
    parentalKey: "sports",
  },
  {
    id: "vod",
    label: "nav.playlists",
    render: navigationIcon("playlist"),
    view: "vod",
  },
  {
    id: "calendar",
    label: "nav.calendar",
    render: navigationIcon("calendar"),
    view: "calendar",
    parentalKey: "calendar",
  },
  {
    id: "library",
    label: "nav.library",
    render: navigationIcon("library"),
    view: "library",
    parentalKey: "library",
  },
  {
    id: "collections",
    label: "Collections",
    render: navigationIcon("collections"),
    view: "collections-hub",
  },
  {
    id: "downloads",
    label: "nav.downloads",
    render: navigationIcon("download"),
    view: "downloads",
  },
  {
    id: "addons",
    label: "nav.addons",
    render: navigationIcon("addons"),
    view: "addons",
    parentalKey: "addons",
  },
  {
    id: "settings",
    label: "nav.settings",
    render: navigationIcon("settings"),
    view: "settings",
    pinGated: true,
  },
];

export const NAV_ITEMS: NavItem[] = NAV_ITEMS_ALL;

export function useAvailableNavItems(): NavItem[] {
  const sportsEnabled = useSportsEnabled();
  const pluginCatalogs = usePluginCataloguesAvailable();
  const features = useInstallFeatures();
  return NAV_ITEMS.filter(
    (item) =>
      (item.id !== "sports" || sportsEnabled) &&
      (item.id !== "plugins" || (pluginCatalogs && features.plugins)),
  );
}

export function applyNavCustomization(items: NavItem[], cfg: NavCustomization): NavItem[] {
  return customizeNavigation(items, cfg);
}

export function effectiveNavOrder(cfg: NavCustomization): NavItemId[] {
  const all = NAV_ITEMS.map((it) => it.id);
  const known = new Set<string>(all);
  const out: NavItemId[] = [];
  for (const id of cfg.order) {
    if (known.has(id)) out.push(id as NavItemId);
  }
  const seen = new Set<string>(out);
  for (const id of all) {
    if (!seen.has(id)) out.push(id);
  }
  return out;
}

export function moveNavItem(
  cfg: NavCustomization,
  fromId: string,
  toId: string,
  position: "before" | "after",
): NavCustomization {
  if (fromId === toId) return cfg;
  const next = effectiveNavOrder(cfg).filter((id) => id !== fromId);
  const anchor = next.indexOf(toId as NavItemId);
  if (anchor < 0) return cfg;
  next.splice(position === "after" ? anchor + 1 : anchor, 0, fromId as NavItemId);
  return { ...cfg, order: next };
}

export function toggleNavHidden(cfg: NavCustomization, id: string): NavCustomization {
  const hidden = cfg.hidden.includes(id) ? cfg.hidden.filter((x) => x !== id) : [...cfg.hidden, id];
  return { ...cfg, hidden };
}

export function renameNavItem(cfg: NavCustomization, id: string, label: string): NavCustomization {
  const trimmed = label.trim();
  const renamed = { ...cfg.renamed };
  if (trimmed) renamed[id] = trimmed;
  else delete renamed[id];
  return { ...cfg, renamed };
}

export function resetNavCustomization(): NavCustomization {
  return { order: [], hidden: [], renamed: {} };
}
