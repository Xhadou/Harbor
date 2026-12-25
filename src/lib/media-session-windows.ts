import { listen } from "@tauri-apps/api/event";
import { getCurrentWindow } from "@tauri-apps/api/window";
import { isWindowsDesktop } from "@/lib/platform";

// What the media keys and the system's playback card need on Windows and not on a Mac.

let windowFocused = typeof document === "undefined" || document.hasFocus();

/** Windows moves its own clock only when told, so a playing video repeats where it is. */
const TIMELINE_MS = 5_000;

export const staleOnWindows = (sinceLastMs: number): boolean =>
  isWindowsDesktop() && sinceLastMs >= TIMELINE_MS;

/**
 * Windows sends the keys to whoever published a session last. Without one they are not
 * for Harbor, and a video paused behind another window must not start by surprise.
 */
export function refusesMediaKey(published: boolean, playing: boolean): boolean {
  return isWindowsDesktop() && (!published || (!playing && !windowFocused));
}

/** Follows the window's focus for `refusesMediaKey`. */
export function startMediaSessionWindowTracking(): () => void {
  if (!("__TAURI_INTERNALS__" in window) || !isWindowsDesktop()) return () => {};
  let live = true;
  let heard = false;
  let unlisten: (() => void) | undefined;
  void listen<{ focused: boolean; minimized: boolean }>("harbor://window-activity", (event) => {
    if (!live) return;
    heard = true;
    windowFocused = event.payload.focused && !event.payload.minimized;
  })
    .then(async (stop) => {
      if (!live) {
        stop();
        return;
      }
      unlisten = stop;
      const focused = await getCurrentWindow().isFocused();
      // An event that came while asking is newer than the answer.
      if (live && !heard) windowFocused = focused;
    })
    .catch(() => {});
  return () => {
    live = false;
    unlisten?.();
  };
}
