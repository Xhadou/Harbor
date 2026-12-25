import { useRef, useState, type RefObject } from "react";
import { flushSync } from "react-dom";
import { isHarborDesktop } from "./platform";

/**
 * A block that grows to show more, and shrinks back, with the change seen
 * (macOS). For the options that reveal more where they are ("See all (8)",
 * "Show more"): without this the rest appears, or is gone, in one frame and
 * everything under it jumps.
 *
 * A component opts in by giving the ref of the block whose height changes.
 */

const GLIDE_MS = 420;
const EASE = "cubic-bezier(0.4, 0, 0.2, 1)";

const running = new WeakMap<HTMLElement, Animation>();

function glides(box: HTMLElement | null): box is HTMLElement {
  return (
    !!box && isHarborDesktop() && !window.matchMedia("(prefers-reduced-motion: reduce)").matches
  );
}

/** Where the block is now, mid-glide included, and the end of any glide it was in. */
function takeHeight(box: HTMLElement): number {
  const height = box.offsetHeight;
  running.get(box)?.cancel();
  running.delete(box);
  box.style.removeProperty("overflow");
  box.style.removeProperty("min-height");
  return height;
}

function glide(box: HTMLElement, from: number, to: number, done?: () => void): void {
  if (from === to) {
    done?.();
    return;
  }
  box.style.overflow = "clip";
  box.style.minHeight = "0";
  const animation = box.animate([{ height: `${from}px` }, { height: `${to}px` }], {
    duration: GLIDE_MS,
    easing: EASE,
    fill: "forwards",
  });
  running.set(box, animation);
  animation.finished.then(
    () => {
      done?.();
      takeHeight(box);
    },
    // Cancelled by the next glide, which has taken over.
    () => {},
  );
}

/** Makes a change that adds to the block ("Show more" adding rows), and grows into it. */
export function growInto(box: HTMLElement | null, change: () => void): void {
  if (!glides(box)) {
    change();
    return;
  }
  const from = takeHeight(box);
  flushSync(change);
  glide(box, from, box.offsetHeight);
}

/**
 * The state of a "show more / show less" block. `open` is what was asked for
 * (the button's words); `shown` is what to render, which stays whole until the
 * block has finished closing over it.
 */
export function useGlideOpen(box: RefObject<HTMLElement | null>) {
  const [open, setOpen] = useState(false);
  const [held, setHeld] = useState(false);
  const openRef = useRef(open);
  openRef.current = open;

  const toggle = () => {
    const next = !openRef.current;
    openRef.current = next;
    const el = box.current;
    if (!glides(el)) {
      setHeld(false);
      setOpen(next);
      return;
    }
    const from = takeHeight(el);
    if (next) {
      flushSync(() => {
        setHeld(false);
        setOpen(true);
      });
      glide(el, from, el.offsetHeight);
      return;
    }
    // Closed once to learn the height to close to, then whole again while it gets there.
    flushSync(() => {
      setHeld(false);
      setOpen(false);
    });
    const to = el.offsetHeight;
    flushSync(() => setHeld(true));
    glide(el, from, to, () => flushSync(() => setHeld(false)));
  };

  /** Closed again at once: the block now holds something else. */
  const reset = () => {
    openRef.current = false;
    setHeld(false);
    setOpen(false);
  };

  return { open, shown: open || held, toggle, reset };
}
