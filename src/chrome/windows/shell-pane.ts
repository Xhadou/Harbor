import type { NativeLayout } from "@/chrome/mac/native-events";
import { shellBus } from "./shell-bus";

// Where the floating sidebar is and how it moves. The numbers are the Mac's
// (SidebarHost.swift, ChromeButtons.swift), so a page is laid out the same beside both.

export const PANE = { width: 240, margin: 8, slideMs: 340, ease: "cubic-bezier(0.3, 0, 0.1, 1)" };
const TITLEBAR = 52;
/** The window's three buttons, top right. */
export const WINDOW_BUTTONS = { width: 46 * 3, height: 32 };

export type SidebarRequest = { visible: boolean; collapsed: boolean; slide?: boolean };

export type PaneState = {
  /** The page in front has a sidebar, whether or not the person keeps it hidden. */
  wanted: boolean;
  shown: boolean;
  /** It slides to this state; otherwise it is there at once. */
  slides: boolean;
};

/**
 * The pane slides when the person shows or hides it, and when the page says its own change
 * is one to slide for. The same request again leaves a slide under way alone.
 */
export function nextPane(
  before: PaneState | null,
  request: SidebarRequest,
  still: boolean,
): PaneState {
  const wanted = request.visible;
  const shown = wanted && !request.collapsed;
  if (before && before.shown === shown) {
    return before.wanted === wanted ? before : { ...before, wanted };
  }
  const slides = before !== null && !still && ((before.wanted && wanted) || request.slide === true);
  return { wanted, shown, slides };
}

/** `rtl`: the sidebar is on the right, under the window's buttons, and so is what follows it. */
export function layoutReport(shown: boolean, motionMs: number, rtl: boolean): NativeLayout {
  return {
    titlebarInset: TITLEBAR,
    sidebarWidth: shown ? PANE.width : 0,
    sidebarVisible: shown,
    controlsInset: rtl ? WINDOW_BUTTONS.width + 12 : 16,
    sidebarMotionMs: motionMs,
  };
}

let pane: PaneState | null = null;
const listeners = new Set<() => void>();

function report(motionMs = 0): void {
  shellBus.report(
    "layout",
    layoutReport(pane?.shown ?? false, motionMs, document.documentElement.dir === "rtl"),
  );
}

function cannotMove(): boolean {
  return (
    document.visibilityState === "hidden" ||
    (window.matchMedia?.("(prefers-reduced-motion: reduce)").matches ?? false)
  );
}

function take(): void {
  const request = shellBus.read<SidebarRequest>("mac_native_sidebar_set");
  if (!request) return;
  const before = pane;
  pane = nextPane(before, request, cannotMove());
  const moved = before?.shown !== pane.shown;
  if (before !== pane) for (const listener of listeners) listener();
  const motionMs = moved && pane.slides ? PANE.slideMs : 0;
  // Asked from inside a render's effects, and the answer has the page lay itself out at
  // once, which React only allows after them. Still the same frame, so both move together.
  queueMicrotask(() => report(motionMs));
}

/** Answers the page's requests with where the pane is, as the native side does. */
export function startShellPane(): () => void {
  const stop = shellBus.subscribe((command) => {
    if (command === "mac_native_sidebar_set") take();
    else if (command === "mac_native_toolbar_set") report();
  });
  take();
  return stop;
}

/** For `useSyncExternalStore`. */
export const shellPaneStore = [
  (listener: () => void) => {
    listeners.add(listener);
    return () => {
      listeners.delete(listener);
    };
  },
  () => pane,
] as const;
