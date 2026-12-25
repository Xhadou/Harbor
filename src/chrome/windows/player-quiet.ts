import { useEffect, useSyncExternalStore } from "react";
import { isWindowsDesktop } from "@/lib/platform";
import { getLeaveConfirm, subscribeLeaveConfirm } from "@/lib/player/leave-confirm";

/**
 * While the player hides its controls, the window's buttons over it fade with them
 * (`shell.css`). Under "Leave the show?" the controls go, but the window can be closed.
 *
 * As the small picture-in-picture window, Harbor's has no buttons at all.
 */
export function usePlayerQuiet(quiet: boolean, small: boolean): void {
  const asking = useSyncExternalStore(subscribeLeaveConfirm, getLeaveConfirm).open;
  const hides = small || (quiet && !asking);
  useEffect(() => {
    if (!hides || !isWindowsDesktop()) return;
    const root = document.documentElement;
    root.dataset.playerQuiet = "";
    return () => {
      delete root.dataset.playerQuiet;
    };
  }, [hides]);
  useEffect(() => {
    if (!small || !isWindowsDesktop()) return;
    const root = document.documentElement;
    root.dataset.playerSmall = "";
    return () => {
      delete root.dataset.playerSmall;
    };
  }, [small]);
}
