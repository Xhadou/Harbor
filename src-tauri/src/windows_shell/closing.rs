//! Closing the main window quits Harbor, or hides it in the tray if the person chose that.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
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
/// Nor must an mpv that hangs. Pausing makes the page save where the film was left.
const PAUSE_LIMIT: Duration = Duration::from_millis(500);

static QUITTING: AtomicBool = AtomicBool::new(false);
/// What Harbor was opened with while it was on its way out.
static OPEN_AGAIN: Mutex<Option<Vec<String>>> = Mutex::new(None);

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
    if QUITTING.swap(true, Ordering::SeqCst) {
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
        // A task of its own: mpv answers on the thread that asks, which it may never give back.
        let for_pause = app.clone();
        let pause = tauri::async_runtime::spawn(async move {
            crate::mpv::mpv_set_property(for_pause.state(), "pause".into(), true.into()).await
        });
        if tokio::time::timeout(PAUSE_LIMIT, pause).await.is_err() {
            eprintln!("[harbor::windows] quitting without waiting for mpv");
        }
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

/// A page that is loaded again leaves its player without closing it. Whatever that had going
/// ends here, or the film would play on with no way to stop it.
pub(crate) fn page_started(app: &AppHandle) {
    static ONCE: AtomicBool = AtomicBool::new(false);
    if !ONCE.swap(true, Ordering::SeqCst) {
        return;
    }
    crate::power::page_says(false);
    crate::media_controls_win::clear();
    let app = app.clone();
    tauri::async_runtime::spawn(async move {
        let results = [
            crate::pip_window::pip_window_exit(app.clone(), app.state()).await,
            crate::pip::window_pip_exit(app.clone(), app.state()).await,
        ];
        for error in results.into_iter().filter_map(Result::err) {
            eprintln!("[harbor::windows] small window after a reload: {error}");
        }
        let _ = crate::mpv::mpv_stop(app.clone(), app.state()).await;
    });
}

/// Whether a second Harbor's launch came too late for this one, whose window is already gone.
/// `args` are kept, and `open_again` acts on them.
#[cfg_attr(debug_assertions, allow(dead_code))]
pub(crate) fn keep_for_next(args: &[String]) -> bool {
    let quitting = QUITTING.load(Ordering::SeqCst);
    if quitting {
        // The first is the program itself.
        let args = args.iter().skip(1).cloned().collect();
        *OPEN_AGAIN.lock().unwrap_or_else(|e| e.into_inner()) = Some(args);
    }
    quitting
}

/// The last thing Harbor does. Any earlier, this one's shutdown would undo what the new one
/// has just set up, such as who opens stremio:// links.
pub(crate) fn open_again() {
    let Some(args) = OPEN_AGAIN.lock().unwrap_or_else(|e| e.into_inner()).take() else {
        return;
    };
    let started = std::env::current_exe()
        .and_then(|program| std::process::Command::new(program).args(args).spawn());
    if let Err(error) = started {
        eprintln!("[harbor::windows] not opened again: {error}");
    }
}
