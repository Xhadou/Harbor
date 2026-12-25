import { useEffect } from "react";
import { dragWindow, toggleMaximize } from "./window-actions";
import { WINDOW_BUTTONS } from "./shell-pane";

/** Anything that answers a press by itself. A drag region of the page's own is Tauri's to move. */
const TAKES_THE_PRESS =
  "a, button, input, select, textarea, label, summary, [role='button'], [role='slider'], " +
  "[role='tab'], [role='option'], [contenteditable], [draggable='true'], [data-tauri-drag-region]";

/** Whether a press here is on the window's own top strip rather than on something in the page. */
export function pressesTopStrip(target: Element, y: number): boolean {
  if (y >= WINDOW_BUTTONS.height || target.closest(TAKES_THE_PRESS)) return false;
  return getComputedStyle(target).cursor !== "pointer";
}

/**
 * The top of the window moves it and a double click there maximises it, on every layer: the
 * page, a dialog, the sign-in page. The small picture-in-picture window is only moved.
 * Listened for on the way down, as nothing the press lands on is asked to know about it.
 */
export function useWindowDrag(enabled: boolean): void {
  useEffect(() => {
    if (!enabled) return;
    const onDown = (e: MouseEvent) => {
      if (e.button !== 0 || !(e.target instanceof Element)) return;
      if (!pressesTopStrip(e.target, e.clientY)) return;
      e.preventDefault();
      // Beside a dialog a press closes it, but this one only takes hold of the window.
      if (!document.getElementById("root")?.contains(e.target)) e.stopPropagation();
      if (e.detail !== 2) dragWindow();
      else if (document.documentElement.dataset.playerSmall === undefined) toggleMaximize();
    };
    window.addEventListener("mousedown", onDown, true);
    return () => window.removeEventListener("mousedown", onDown, true);
  }, [enabled]);
}
