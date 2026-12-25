//! Closing the main window quits Harbor, or hides it in the tray if the person chose that.

use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use tauri::{AppHandle, Emitter, Manager, Window};

/// Asks the page to save what it still holds; it answers with `harbor_flush_done`.
const APP_CLOSING_EVENT: &str = "harbor://app-closing";
/// Tells the page that the window is put away while Harbor runs on, as on a Mac.
const WINDOW_CLOSED_EVENT: &str = "harbor://window-closed";
const POLL: Duration = Duration::from_millis(50);
/// A page that hangs must not keep Harbor from closing. A little longer than the page allows
/// itself for sending what was just watched (src/lib/updater/save-before-exit.ts).
const MAX_POLLS: u32 = 65;

/// Call from the main window's close request, after preventing the close.
pub(crate) fn requested(window: &Window) {
    if crate::tray::close_to_tray() {
        put_away(window);
    } else {
        quit(window.app_handle());
    }
}

fn put_away(window: &Window) {
    let _ = window.emit(WINDOW_CLOSED_EVENT, ());
    let window = window.clone();
    tauri::async_runtime::spawn(async move {
        // Hidden in full screen, it would come back without its frame's size.
        if window.is_fullscreen().unwrap_or(false) {
            let app = window.app_handle();
            let _ = crate::fullscreen::window_fullscreen_exit(app.clone(), app.state(), None).await;
        }
        let _ = window.hide();
    });
}

/// Ends Harbor once the page has saved. The window goes at once, so closing feels immediate.
pub(crate) fn quit(app: &AppHandle) {
    static STARTED: AtomicBool = AtomicBool::new(false);
    if STARTED.swap(true, Ordering::SeqCst) {
        return;
    }
    let app = app.clone();
    // Not on the main thread: the page and its answer both need that one.
    tauri::async_runtime::spawn(async move {
        crate::CLOSE_FLUSH_DONE.store(false, Ordering::SeqCst);
        let _ = app.emit_to("main", APP_CLOSING_EVENT, ());
        for (_, window) in app.webview_windows() {
            let _ = window.hide();
        }
        let _ = crate::mpv::mpv_set_property(app.state(), "pause".into(), true.into()).await;
        for _ in 0..MAX_POLLS {
            if crate::CLOSE_FLUSH_DONE.load(Ordering::SeqCst) {
                break;
            }
            tokio::time::sleep(POLL).await;
        }
        // Services are stopped on the way out (RunEvent::Exit).
        app.exit(0);
    });
}
