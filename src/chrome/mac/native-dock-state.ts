import { useEffect, useSyncExternalStore } from "react";
import {
  createQuitMenu,
  dockRecent,
  subscribeDockRecent,
  type DockRecent,
  type QuitMenu,
} from "@/lib/dock-menu";
import { useT } from "@/lib/i18n/translate";
import { hasJumpList, setJumpList } from "@/chrome/windows/jump-list";
import { useActiveKid, useProfiles } from "@/lib/profiles";
import { pushNativeState } from "./native-events";

const quitMenu = createQuitMenu();
const NONE: DockRecent[] = [];

/** What the menu lists while Harbor is quit, wherever this computer keeps it. */
export function saveQuitMenu(menu: Partial<QuitMenu>): void {
  if (hasJumpList()) setJumpList(menu);
  else pushNativeState("mac_native_dock_save", menu);
}

/** Home's list is empty until its library has loaded; saving then would lose the titles. */
const SETTLE_MS = 5000;

/**
 * Keeps the Dock icon's menu (DockMenu.swift) in step with Continue Watching. While
 * the player is up the menu is left empty: the menu bar's commands are ignored then
 * too, since routing underneath the player would change the page it returns to.
 * The menu for when Harbor is quit is saved to disk alongside. On Windows that one is the
 * taskbar button's menu, open or not.
 */
export function useDockMenuState(playerActive: boolean): void {
  const t = useT();
  const listed = useSyncExternalStore(subscribeDockRecent, dockRecent, dockRecent);
  // Home can still hold the last grown-up's titles, so a child's profile lists none.
  const isKid = useActiveKid() !== null;
  const recent = isKid ? NONE : listed;
  useEffect(() => {
    pushNativeState(
      "mac_native_dock_set",
      playerActive
        ? { recentTitle: "", recent: [] }
        : {
            recentTitle: t("Continue Watching"),
            recent,
            search: t("Search"),
            settings: t("Settings"),
          },
    );
  }, [playerActive, recent, t]);

  const { activeProfile } = useProfiles();
  const profileId = activeProfile?.id;
  const hasPin = Boolean(activeProfile?.passwordHash);
  useEffect(() => {
    if (!profileId) return;
    const menu = quitMenu({
      profileId,
      hasPin,
      recent,
      recentTitle: t("Continue Watching"),
      search: t("Search"),
      settings: t("Settings"),
    });
    // Removing titles is written at once; a quit must not beat it.
    const timer = window.setTimeout(() => saveQuitMenu(menu), hasPin ? 0 : SETTLE_MS);
    return () => window.clearTimeout(timer);
  }, [profileId, hasPin, recent, t]);
}
