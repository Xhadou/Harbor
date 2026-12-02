import { invoke } from "@tauri-apps/api/core";
import { isMacDesktop, isWeb } from "@/lib/platform";

/**
 * Hides the Mac pointer until the mouse next moves (`cursor_mac.rs`).
 *
 * WebKit applies the player's `cursor: none` only on a mouse move, so when the
 * controls hide with the mouse still, or Harbor comes back from another app,
 * the arrow can stay over the video. The system hide is screen-wide, so it is
 * only asked for while Harbor's window has focus.
 */
export function hideMacPointerUntilMoved(): void {
  if (isWeb() || !isMacDesktop() || !document.hasFocus()) return;
  void invoke("mac_cursor_hide_until_moved").catch((e) =>
    console.warn("[harbor] mac_cursor_hide_until_moved failed", e),
  );
}
