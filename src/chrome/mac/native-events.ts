import { invoke } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";
import { shellBus } from "@/chrome/windows/shell-bus";
import { isMacDesktop } from "@/lib/platform";
import { registerOnPage, subscribe } from "./native-subscription";

export const IS_TAURI = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

/**
 * Whether a native shell (the HarborNative Swift package) draws the sidebar and buttons.
 * Without one the state goes to `shellBus` and the events come from the page itself: the
 * Windows shell, or a preview driven by hand.
 */
export function hasNativeShell(): boolean {
  return IS_TAURI && isMacDesktop();
}

// Events from the HarborNative Swift package, re-emitted by Rust
// (src-tauri/src/mac_native/mod.rs) as `mac-native://<kind>`.

export type NativeSearchKey = "ArrowUp" | "ArrowDown" | "Enter" | "Escape";

export type NativeLayout = {
  titlebarInset: number;
  sidebarWidth: number;
  sidebarVisible: boolean;
  /** Where a control in the top-left corner can start, clear of the traffic lights. */
  controlsInset: number;
  /** How long the sidebar takes to slide to this state, in ms; absent or 0 when it changed at once. */
  sidebarMotionMs?: number;
};

/** A native control's place in the window, in points from its left and bottom edges. */
export type NativeOriginRect = { left: number; bottom: number; width: number; height: number };

export type NativeEventPayloads = {
  /** `from`: where the pressed control is, for a page that opens out of it (the Settings gear). */
  "sidebar-select": { id: string; from?: NativeOriginRect };
  "sidebar-account": Record<string, never>;
  "toolbar-back": Record<string, never>;
  "toolbar-toggle-sidebar": Record<string, never>;
  "search-text": { text: string };
  "search-begin": Record<string, never>;
  "search-end": Record<string, never>;
  "search-key": { key: NativeSearchKey; shift: boolean };
  layout: NativeLayout;
  /** The window entered or left macOS full screen, by any route. */
  fullscreen: { on: boolean };
  /** Height in points of the title bar AppKit has slid in over a full screen window; 0 while hidden. */
  "fullscreen-bar": { height: number };
  menu: { action: string };
  /**
   * A choice from the Dock icon's menu; `id` is the title for `resume`. The taskbar's menu
   * on Windows also says whose title it is.
   */
  dock: { action: "resume" | "search" | "settings"; id?: string; profileId?: string };
};

export type NativeEventKind = keyof NativeEventPayloads;

/**
 * Listens for one kind of native event. `onReady` runs once the listener is
 * registered; see `subscribe` for why a request for state has to wait for it.
 */
export function onNativeEvent<K extends NativeEventKind>(
  kind: K,
  handler: (payload: NativeEventPayloads[K]) => void,
  onReady?: () => void,
): () => void {
  const name = `mac-native://${kind}`;
  return subscribe<NativeEventPayloads[K]>(
    hasNativeShell()
      ? (deliver) => listen<NativeEventPayloads[K]>(name, (e) => deliver(e.payload))
      : registerOnPage(window, name),
    handler,
    onReady,
  );
}

export type NativeStateCommand =
  | "mac_native_sidebar_set"
  | "mac_native_toolbar_set"
  | "mac_native_search_set"
  | "mac_native_dock_set"
  | "mac_native_dock_save";

export function pushNativeState(command: NativeStateCommand, payload: unknown): void {
  pushNativeJson(command, JSON.stringify(payload));
}

export function pushNativeJson(command: NativeStateCommand, json: string): void {
  if (!hasNativeShell()) {
    shellBus.push(command, json);
    return;
  }
  void invoke(command, { payload: json }).catch((e) =>
    console.warn(`[harbor] ${command} failed`, e),
  );
}

/** DOM event carrying keys the native search field hands to the web results. */
export const NATIVE_SEARCH_KEY_EVENT = "harbor:native-search-key";
export type NativeSearchKeyDetail = NativeEventPayloads["search-key"];
