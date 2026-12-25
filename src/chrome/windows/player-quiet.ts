import { useEffect, useSyncExternalStore } from "react";
import { isWindowsDesktop } from "@/lib/platform";
import { getLeaveConfirm, subscribeLeaveConfirm } from "@/lib/player/leave-confirm";

/**
 * While the player hides its controls, the window's buttons over it fade with them
 * (`shell.css`). Under "Leave the show?" the controls go, but the window can be closed.
 */
export function usePlayerQuiet(quiet: boolean): void {
  const asking = useSyncExternalStore(subscribeLeaveConfirm, getLeaveConfirm).open;
  const hides = quiet && !asking;
  useEffect(() => {
    if (!hides || !isWindowsDesktop()) return;
    const root = document.documentElement;
    root.dataset.playerQuiet = "";
    return () => {
      delete root.dataset.playerQuiet;
    };
  }, [hides]);
}
