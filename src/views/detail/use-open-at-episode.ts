import { useCallback, useEffect, useRef } from "react";
import type { OpeningEpisode } from "@/lib/opening-episode";

type Target = NonNullable<OpeningEpisode>;

// Artwork and sections above the list arrive after the first scroll and push it down.
const HOLD_MS = 15_000;
const LEFT_THE_TOP_PX = 240;
const FIND_TRIES = 60;

function findRow(root: HTMLElement, target: Target): HTMLElement | null {
  const wanted = String(target.episode);
  const at = root.querySelectorAll<HTMLElement>("[data-ep]")[target.index];
  return at?.dataset.ep === wanted ? at : root.querySelector<HTMLElement>(`[data-ep="${wanted}"]`);
}

function centerInStrip(row: HTMLElement) {
  const strip = row.closest<HTMLElement>(".overflow-x-auto");
  if (!strip) return;
  const r = row.getBoundingClientRect();
  const s = strip.getBoundingClientRect();
  const off = r.left + r.width / 2 - (s.left + s.width / 2);
  if (Math.abs(off) > 2) strip.scrollLeft += off;
}

/**
 * Scrolls a show's page to `target` once when it opens, and keeps it there until the viewer
 * scrolls. A season picked by hand leaves the page alone, so the season buttons stay under the
 * pointer. Call the returned function before changing season for the viewer.
 */
export function useOpenAtEpisode({
  scrollRef,
  titleId,
  listKey,
  target,
  ready,
  enabled,
  keepPlace,
  beforeScroll,
}: {
  scrollRef: React.RefObject<HTMLElement | null>;
  titleId: string;
  listKey: string;
  target: OpeningEpisode;
  ready: boolean;
  enabled: boolean;
  /** The page was gone back to and returns to where it was left. */
  keepPlace: boolean;
  beforeScroll?: (target: Target) => void;
}): () => void {
  const doneRef = useRef<string | null>(null);
  const pickedRef = useRef(false);
  const viewerMovedRef = useRef(false);
  const holdRef = useRef<{ target: Target; until: number } | null>(null);
  const beforeRef = useRef(beforeScroll);
  beforeRef.current = beforeScroll;

  useEffect(() => {
    doneRef.current = null;
    pickedRef.current = false;
    viewerMovedRef.current = keepPlace;
    holdRef.current = null;
  }, [titleId, keepPlace]);

  const settle = useCallback((): boolean => {
    const hold = holdRef.current;
    const root = scrollRef.current;
    if (!hold || !root) return true;
    if (performance.now() > hold.until) {
      holdRef.current = null;
      return true;
    }
    const row = findRow(root, hold.target);
    if (!row) return false;
    centerInStrip(row);
    const r = row.getBoundingClientRect();
    const page = root.getBoundingClientRect();
    const off = r.top + r.height / 2 - (page.top + page.height / 2);
    if (Math.abs(off) > 2) {
      const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
      root.scrollTo({ top: root.scrollTop + off, behavior: still ? "auto" : "smooth" });
    }
    return true;
  }, [scrollRef]);

  useEffect(() => {
    const root = scrollRef.current;
    if (!root || !enabled) return;
    const release = () => {
      viewerMovedRef.current = true;
      holdRef.current = null;
    };
    const sizes = new ResizeObserver(() => settle());
    for (const child of Array.from(root.children)) sizes.observe(child);
    const passive = { passive: true, capture: true } as const;
    root.addEventListener("wheel", release, passive);
    root.addEventListener("touchstart", release, passive);
    root.addEventListener("pointerdown", release, passive);
    window.addEventListener("keydown", release, true);
    return () => {
      sizes.disconnect();
      root.removeEventListener("wheel", release, passive);
      root.removeEventListener("touchstart", release, passive);
      root.removeEventListener("pointerdown", release, passive);
      window.removeEventListener("keydown", release, true);
    };
  }, [scrollRef, enabled, settle]);

  const index = target?.index;
  const episode = target?.episode;
  useEffect(() => {
    const root = scrollRef.current;
    if (!enabled || !ready || !root) return;
    const key = `${titleId}|${listKey}`;
    const holding = holdRef.current != null && performance.now() < holdRef.current.until;
    if (doneRef.current === key && !holding) return;
    let frame = 0;
    let tries = 0;
    const whenDrawn = (run: () => boolean) => {
      const attempt = () => {
        if (!run() && tries++ < FIND_TRIES) frame = requestAnimationFrame(attempt);
      };
      frame = requestAnimationFrame(attempt);
    };
    const next = index != null && episode != null ? { index, episode } : null;
    if (pickedRef.current) {
      pickedRef.current = false;
      doneRef.current = key;
      if (next && next.index > 0) {
        beforeRef.current?.(next);
        whenDrawn(() => {
          const row = findRow(root, next);
          if (row) centerInStrip(row);
          return row != null;
        });
      }
      return () => cancelAnimationFrame(frame);
    }
    // What was watched can arrive late, so a page with nowhere to go yet stays open to it.
    if (!next || next.index === 0) return;
    doneRef.current = key;
    if (!holding && (viewerMovedRef.current || root.scrollTop > LEFT_THE_TOP_PX)) return;
    beforeRef.current?.(next);
    holdRef.current = { target: next, until: performance.now() + HOLD_MS };
    whenDrawn(settle);
    return () => cancelAnimationFrame(frame);
  }, [enabled, ready, titleId, listKey, index, episode, scrollRef, settle]);

  return useCallback(() => {
    pickedRef.current = true;
    holdRef.current = null;
  }, []);
}
