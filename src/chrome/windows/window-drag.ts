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
 * Whether a press is on the scroll bar of what it lands on. The bars lie over the page, so only
 * the place tells: they are 10 px wide (`scrollbar-width: thin`), on the side where lines end.
 */
export function pressesScrollBar(target: Element, x: number): boolean {
  if (target.scrollHeight <= target.clientHeight) return false;
  const style = getComputedStyle(target);
  if (!/auto|scroll/.test(style.overflowY) || style.scrollbarWidth === "none") return false;
  const box = target.getBoundingClientRect();
  const inside = style.direction === "rtl" ? x - box.left : box.right - x;
  return inside >= 0 && inside <= 10;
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
      // On something that scrolls and is a drag region as well, Tauri would move the window.
      if (e.target.matches("[data-tauri-drag-region]") && pressesScrollBar(e.target, e.clientX)) {
        return e.stopPropagation();
      }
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
