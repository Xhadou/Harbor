import { useEffect, useSyncExternalStore } from "react";
import { createQuitMenu, dockRecent, subscribeDockRecent } from "@/lib/dock-menu";
import { useT } from "@/lib/i18n/translate";
import { useProfiles } from "@/lib/profiles";
import { pushNativeState } from "./native-events";

const quitMenu = createQuitMenu();

/** Home's list is empty until its library has loaded; saving then would lose the titles. */
const SETTLE_MS = 5000;

/**
 * Keeps the Dock icon's menu (DockMenu.swift) in step with Continue Watching. While
 * the player is up the menu is left empty: the menu bar's commands are ignored then
 * too, since routing underneath the player would change the page it returns to.
 * The menu for when Harbor is quit is saved to disk alongside.
 */
export function useDockMenuState(playerActive: boolean): void {
  const t = useT();
  const recent = useSyncExternalStore(subscribeDockRecent, dockRecent, dockRecent);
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
    const timer = window.setTimeout(
      () => pushNativeState("mac_native_dock_save", menu),
      hasPin ? 0 : SETTLE_MS,
    );
    return () => window.clearTimeout(timer);
  }, [profileId, hasPin, recent, t]);
}
