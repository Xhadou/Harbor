import { useLayoutEffect, useRef, useState, type RefObject } from "react";
import { useReducedMotion } from "./use-reduced-motion";

/**
 * A list whose removed items leave with motion instead of vanishing in one frame.
 * Opt-in per component (no page-wide watcher): the component renders `entries`, marks
 * an entry's root with `data-leaving-key={key}` and, while `leaving`, `data-leaving`.
 *
 * 1. An item that drops out of `items`, for any reason (dismissed, marked watched,
 *    removed elsewhere), stays rendered where it was, flagged `leaving`, for `exitMs`:
 *    the component's CSS fades and shrinks it in place.
 * 2. Then it is removed, and every other entry slides from where it stood to its new
 *    place (FLIP, on the `translate` property so it never fights a card's own transform).
 *
 * A wholesale change (a profile switch, the first load) is not animated: it is a
 * different list, not one that lost an item.
 */
export type LeavingEntry<T> = { key: string; item: T; leaving: boolean };

const SLIDE_EASE = "cubic-bezier(0.4, 0, 0.2, 1)";

export function useLeavingList<T>(
  items: readonly T[],
  keyOf: (item: T) => string,
  containerRef: RefObject<HTMLElement | null>,
  { exitMs = 420, slideMs = 520 }: { exitMs?: number; slideMs?: number } = {},
): LeavingEntry<T>[] {
  const reduced = useReducedMotion();
  const leavingRef = useRef(new Map<string, { item: T; after: string | null; until: number }>());
  const prevRef = useRef<LeavingEntry<T>[]>([]);
  const firstRects = useRef<Map<string, DOMRect> | null>(null);
  const [, setTick] = useState(0);

  const currentKeys = new Set(items.map(keyOf));
  const prev = prevRef.current;
  const prevLive = prev.filter((e) => !e.leaving);
  const lost = prevLive.filter((e) => !currentKeys.has(e.key));
  const wholesale = prevLive.length > 0 && lost.length > Math.max(1, prevLive.length / 2);

  if (!reduced && !wholesale) {
    const now = performance.now();
    for (const e of lost) {
      if (leavingRef.current.has(e.key)) continue;
      const i = prev.indexOf(e);
      leavingRef.current.set(e.key, {
        item: e.item,
        after: i > 0 ? prev[i - 1].key : null,
        until: now + exitMs,
      });
    }
  } else if (wholesale) {
    leavingRef.current.clear();
  }
  // An item that came back is no longer leaving.
  for (const key of currentKeys) leavingRef.current.delete(key);

  const entries: LeavingEntry<T>[] = items.map((item) => ({
    key: keyOf(item),
    item,
    leaving: false,
  }));
  for (const [key, l] of leavingRef.current) {
    const at = l.after == null ? 0 : entries.findIndex((e) => e.key === l.after) + 1;
    entries.splice(at, 0, { key, item: l.item, leaving: true });
  }
  prevRef.current = entries;

  // Drop each leaving entry once its exit has played, remembering where everything stood.
  useLayoutEffect(() => {
    if (leavingRef.current.size === 0) return;
    const soonest = Math.min(...[...leavingRef.current.values()].map((l) => l.until));
    const timer = window.setTimeout(
      () => {
        const now = performance.now();
        const rects = new Map<string, DOMRect>();
        containerRef.current
          ?.querySelectorAll<HTMLElement>("[data-leaving-key]")
          .forEach((el) => rects.set(el.dataset.leavingKey!, el.getBoundingClientRect()));
        firstRects.current = rects;
        for (const [key, l] of leavingRef.current) if (l.until <= now + 8) leavingRef.current.delete(key);
        setTick((n) => n + 1);
      },
      Math.max(0, soonest - performance.now()),
    );
    return () => window.clearTimeout(timer);
  });

  // The others slide from where they stood into the gap.
  useLayoutEffect(() => {
    const first = firstRects.current;
    if (!first) return;
    firstRects.current = null;
    containerRef.current?.querySelectorAll<HTMLElement>("[data-leaving-key]").forEach((el) => {
      const before = first.get(el.dataset.leavingKey!);
      if (!before) return;
      const after = el.getBoundingClientRect();
      const dx = before.left - after.left;
      const dy = before.top - after.top;
      if (Math.abs(dx) < 1 && Math.abs(dy) < 1) return;
      el.animate([{ translate: `${dx}px ${dy}px` }, { translate: "0px 0px" }], {
        duration: slideMs,
        easing: SLIDE_EASE,
      });
    });
  });

  return entries;
}
