import { useSyncExternalStore } from "react";
import { isContextReview } from "@/lib/context-review";
import { parseOnboardingFlags } from "@/lib/onboarding";
import { isMacDesktop } from "@/lib/platform";
import { cmpVersion } from "./use-update";

/**
 * The one card that tells someone with this edition about the Swift one. Kept is "due" until it
 * is answered and "done" after; a new installation keeps the version it began with instead, and
 * its first update makes the card due.
 */
const KEY = "harbor.update.edition-card";
const IS_TAURI = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

let due = false;
const listeners = new Set<() => void>();

/** To be called before the app writes anything, while a first launch can still be told. */
export function readEditionNotice(): void {
  if (import.meta.env.DEV) {
    due = new URLSearchParams(window.location.search).has("simulate-edition");
    return;
  }
  if (!IS_TAURI || !isMacDesktop() || isContextReview()) return;
  try {
    const kept = localStorage.getItem(KEY);
    if (kept === "done") return;
    const updated =
      kept === null
        ? parseOnboardingFlags(localStorage.getItem("harbor.onboarding")).onboarded
        : kept === "due" || cmpVersion(__APP_VERSION__, kept) > 0;
    localStorage.setItem(KEY, updated ? "due" : (kept ?? __APP_VERSION__));
    due = updated;
  } catch {
    /* what can't be kept would come back at every launch */
  }
}

export function settleEditionNotice(): void {
  if (!import.meta.env.DEV) {
    try {
      localStorage.setItem(KEY, "done");
    } catch {
      /* private mode */
    }
  }
  due = false;
  for (const fn of listeners) fn();
}

export function editionNoticeDue(): boolean {
  return due;
}

export function useEditionNoticeDue(): boolean {
  return useSyncExternalStore(
    (fn) => {
      listeners.add(fn);
      return () => {
        listeners.delete(fn);
      };
    },
    editionNoticeDue,
    editionNoticeDue,
  );
}
