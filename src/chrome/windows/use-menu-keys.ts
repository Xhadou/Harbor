import { useEffect } from "react";
import { isWindowsDesktop } from "@/lib/platform";
import { useSettings } from "@/lib/settings";
import { menuKeyAction } from "./menu-keys";

/**
 * Runs the menu commands from their keys on Windows, also while something is typed, as a
 * menu's keys do. The press is always taken: left alone, the web view would reload the page
 * or open its own search bar, over a film as well.
 */
export function useMenuKeys(run: (action: string) => void): void {
  const { settings } = useSettings();
  const { hotkeys } = settings;
  useEffect(() => {
    if (!isWindowsDesktop()) return;
    const onKey = (e: KeyboardEvent) => {
      const action = menuKeyAction(e, hotkeys ?? {});
      if (!action) return;
      e.preventDefault();
      if (!e.repeat) run(action);
    };
    window.addEventListener("keydown", onKey, true);
    return () => window.removeEventListener("keydown", onKey, true);
  }, [hotkeys, run]);
}
