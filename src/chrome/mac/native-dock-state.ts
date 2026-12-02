import { useEffect, useSyncExternalStore } from "react";
import { dockRecent, subscribeDockRecent } from "@/lib/dock-menu";
import { useT } from "@/lib/i18n/translate";
import { pushNativeState } from "./native-events";

/**
 * Keeps the Dock icon's menu (DockMenu.swift) in step with Continue Watching. While
 * the player is up the menu is left empty: the menu bar's commands are ignored then
 * too, since routing underneath the player would change the page it returns to.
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
}
