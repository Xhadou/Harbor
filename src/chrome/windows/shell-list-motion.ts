import { useLayoutEffect, useRef, type RefObject } from "react";
import { PANE } from "./shell-pane";

const TIMING: KeyframeAnimationOptions = { duration: PANE.slideMs, easing: PANE.ease };

function reducedMotion(): boolean {
  return window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? true;
}

type Seen = { el: HTMLElement; top: number };

/**
 * When some rows of the list come or go, the ones that stay move to their new place, the new
 * ones fade in and the ones that went fade out where they were. `list` holds `[data-shell-item]`
 * elements; `key` changes with its rows, and `whole` names the list, so that one list taking
 * another's place is left to its own fade.
 */
export function useRowMotion(
  list: RefObject<HTMLElement | null>,
  key: string,
  whole: number,
): void {
  const seen = useRef<{ whole: number; rows: Map<string, Seen> } | null>(null);
  useLayoutEffect(() => {
    const box = list.current;
    if (!box) return;
    const rows = new Map<string, Seen>();
    for (const el of box.querySelectorAll<HTMLElement>("[data-shell-item]")) {
      rows.set(el.dataset.shellItem ?? "", { el, top: el.offsetTop });
    }
    const before = seen.current;
    seen.current = { whole, rows };
    if (!before || before.whole !== whole || reducedMotion()) return;
    for (const [id, { el, top }] of rows) {
      const was = before.rows.get(id);
      if (!was) el.animate([{ opacity: 0 }, { opacity: 1 }], TIMING);
      else if (was.top !== top)
        el.animate(
          [{ transform: `translateY(${was.top - top}px)` }, { transform: "none" }],
          TIMING,
        );
    }
    for (const [id, { el, top }] of before.rows) {
      if (rows.has(id)) continue;
      const ghost = el.cloneNode(true) as HTMLElement;
      ghost.removeAttribute("data-shell-item");
      ghost.inert = true;
      Object.assign(ghost.style, { position: "absolute", insetInline: "0", top: `${top}px` });
      box.append(ghost);
      const fade = ghost.animate([{ opacity: 1 }, { opacity: 0 }], TIMING);
      fade.onfinish = fade.oncancel = () => ghost.remove();
    }
  }, [list, key, whole]);
}
