//! Hides the Mac pointer over the player.
//!
//! WebKit applies a page's CSS `cursor` only when the mouse moves over the
//! view. When the player's controls hide with the mouse still, or after coming
//! back from another app, `cursor: none` is set but the arrow stays on screen.
//! AppKit can hide it until the next move, which is when the page shows the
//! controls (and the arrow) again anyway.

use objc2_app_kit::NSCursor;
use tauri::AppHandle;

#[tauri::command]
pub fn mac_cursor_hide_until_moved(app: AppHandle) -> Result<(), String> {
    app.run_on_main_thread(|| NSCursor::setHiddenUntilMouseMoves(true))
        .map_err(|e| e.to_string())
}
