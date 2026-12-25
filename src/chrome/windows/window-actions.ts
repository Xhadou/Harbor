import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import { getCurrentWindow, type Window } from "@tauri-apps/api/window";
import { useEffect, useState } from "react";
import { IS_TAURI } from "@/chrome/mac/native-events";
import { makeSafeTauriUnlisten } from "@/lib/tauri-unlisten";

// The browser preview has no window of its own to move or close.
const win: Window | null = IS_TAURI ? getCurrentWindow() : null;

const failed = (what: string) => (e: unknown) => console.warn(`[harbor] ${what} failed`, e);

export const minimizeWindow = () => void win?.minimize().catch(failed("minimise"));
export const toggleMaximize = () => void win?.toggleMaximize().catch(failed("maximise"));
export const closeWindow = () => void win?.close().catch(failed("close"));
export const dragWindow = () => void win?.startDragging().catch(failed("drag"));

export type ResizeEdge = Parameters<Window["startResizeDragging"]>[0];
export const resizeWindow = (edge: ResizeEdge) =>
  void win?.startResizeDragging(edge).catch(failed("resize"));

export function useMaximized(): boolean {
  const [maximized, setMaximized] = useState(false);
  useEffect(() => {
    if (!win) return;
    let gone = false;
    let timer = 0;
    const read = () =>
      void win
        .isMaximized()
        .then((now) => {
          if (!gone) setMaximized(now);
        })
        .catch(() => {});
    read();
    const stop = win.onResized(() => {
      window.clearTimeout(timer);
      timer = window.setTimeout(read, 60);
    });
    return () => {
      gone = true;
      window.clearTimeout(timer);
      void stop.then((off) => off()).catch(() => {});
    };
  }, []);
  return maximized;
}

/** In CSS pixels from the page's top left corner. */
export type ButtonRect = { x: number; y: number; width: number; height: number };

/**
 * Tells the native side where the maximise button is, so it can answer Windows'
 * `HTMAXBUTTON` there and the snap layouts open over it. Null while there is no button.
 */
export function shareMaximizeButton(rect: ButtonRect | null): void {
  if (!win) return;
  // The native side counts in the screen's pixels; the page's size tells it how many to one.
  const page = { width: window.innerWidth, height: window.innerHeight };
  void invoke("windows_maximize_button_set", { rect, page }).catch(
    failed("windows_maximize_button_set"),
  );
}

export type ButtonPointer = { hovered: boolean; pressed: boolean };
const AWAY: ButtonPointer = { hovered: false, pressed: false };

/** The pointer over the maximise button, which the page itself no longer hears about. */
export function useMaximizePointer(): ButtonPointer {
  const [pointer, setPointer] = useState(AWAY);
  useEffect(() => {
    if (!win) return;
    let gone = false;
    let stop: (() => void) | undefined;
    void listen<ButtonPointer>("harbor://maximize-button", (e) => setPointer(e.payload))
      .then((off) => {
        stop = makeSafeTauriUnlisten(off);
        if (gone) stop();
      })
      .catch(failed("maximise button events"));
    return () => {
      gone = true;
      stop?.();
    };
  }, []);
  return pointer;
}
