//! Picture in picture on Windows: Harbor's own window made small ("Resize"), and what both
//! styles share, the video's shape. The style with a window of its own is in
//! `pip_window_win.rs`.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;

use tauri::{AppHandle, LogicalSize, Manager};
use windows::Win32::Foundation::{HWND, LPARAM, RECT, WPARAM};

use crate::window_rect::{
    keep_shape, reshape, small_window, video_shape, Grip, Rect, Small, WIDESCREEN,
};
use crate::windows_shell::frame::{
    border, bounds, bring_to, is_full_screen, on_window_thread, put, rescue, screen_of, Screen,
};

/// Width over height of the video in the small window.
static SHAPE: Mutex<f64> = Mutex::new(WIDESCREEN);
/// What the main window was before it was made small.
static BEFORE: Mutex<Option<Before>> = Mutex::new(None);

#[derive(Clone, Copy)]
struct Before {
    place: Rect,
    screen: Screen,
    maximized: bool,
    on_top: bool,
}

fn shape() -> f64 {
    *SHAPE.lock().unwrap_or_else(|e| e.into_inner())
}

/// Asks mpv, so not for its event thread or the window thread.
pub(crate) async fn learn_shape(app: &AppHandle) -> f64 {
    let number = async |name: &str| {
        crate::mpv::mpv_get_property(app.state(), name.to_string())
            .await
            .ok()
            .and_then(|value| value.as_f64())
            .map(|value| value as i64)
    };
    let now = video_shape(
        number("dwidth").await,
        number("dheight").await,
        number("video-params/rotate").await,
    );
    *SHAPE.lock().unwrap_or_else(|e| e.into_inner()) = now;
    now
}

/// The main window's own controls need more room than those of the window made for this.
const MAIN_MINIMUM: (f64, f64) = (360.0, 200.0);
pub(crate) const PIP_MINIMUM: (f64, f64) = (240.0, 135.0);

fn small(hwnd: HWND, screen: Screen, minimum: (f64, f64)) -> Small {
    Small {
        minimum,
        scale: screen.scale,
        frame: border(hwnd),
    }
}

/// Puts a small window where it opens on `screen`.
pub(crate) fn open_on(hwnd: HWND, screen: Screen, minimum: (f64, f64)) {
    // The border depends on the scale, and that on the screen.
    for _ in 0..2 {
        let small = small(hwnd, screen, minimum);
        put(hwnd, small_window(screen.work, small, shape()));
    }
}

/// Answers `WM_SIZING`: the window takes the video's shape while it is dragged by an edge.
///
/// # Safety
/// `lparam` must be the one the message came with.
pub(crate) unsafe fn on_sizing(
    hwnd: HWND,
    minimum: (f64, f64),
    wparam: WPARAM,
    lparam: LPARAM,
) -> bool {
    let (Some(grip), Some(screen)) = (Grip::from_sizing(wparam.0 as u32), screen_of(hwnd)) else {
        return false;
    };
    let wanted = &mut *(lparam.0 as *mut RECT);
    let kept = keep_shape(
        (*wanted).into(),
        grip,
        small(hwnd, screen, minimum),
        shape(),
    );
    *wanted = RECT {
        left: kept.x,
        top: kept.y,
        right: kept.right(),
        bottom: kept.bottom(),
    };
    true
}

/// The next episode may have another shape. The window that shows it follows.
pub(crate) async fn video_changed(app: &AppHandle) {
    let (label, minimum) = if crate::pip_window::is_active(app) {
        (crate::pip_window::PIP_LABEL, PIP_MINIMUM)
    } else if crate::pip::window_pip_is_active(app) {
        ("main", MAIN_MINIMUM)
    } else {
        return;
    };
    let before = shape();
    let now = learn_shape(app).await;
    if (now / before - 1.0).abs() < 0.01 {
        return;
    }
    let result = on_window_thread(app, label, move |_, hwnd| {
        if is_full_screen(hwnd) {
            return Ok(());
        }
        if let (Some(place), Some(screen)) = (bounds(hwnd), screen_of(hwnd)) {
            let small = small(hwnd, screen, minimum);
            put(hwnd, reshape(place, screen.work, small, now));
        }
        Ok(())
    });
    if let Err(error) = result.await {
        eprintln!("[harbor::pip] small window keeps its shape: {error}");
    }
}

/// Answers `WM_SIZING` for the main window while it is the small one.
///
/// # Safety
/// As for `on_sizing`.
pub(crate) unsafe fn on_main_sizing(hwnd: HWND, wparam: WPARAM, lparam: LPARAM) -> bool {
    on_sizing(hwnd, MAIN_MINIMUM, wparam, lparam)
}

pub(crate) async fn shrink_main(app: &AppHandle, active: &AtomicBool) -> Result<(), String> {
    if active.load(Ordering::SeqCst) {
        return Ok(());
    }
    let main = app
        .get_webview_window("main")
        .ok_or_else(|| "main window missing".to_string())?;
    if main.is_fullscreen().unwrap_or(false) {
        crate::fullscreen::window_fullscreen_exit(app.clone(), app.state(), None).await?;
    }
    learn_shape(app).await;
    // The small size is not the one to open with next time.
    crate::window_placement::pause_for_transition(app, true);
    active.store(true, Ordering::SeqCst);
    let shrunk = on_window_thread(app, "main", |main, hwnd| {
        let screen = screen_of(hwnd).ok_or_else(|| "no screen".to_string())?;
        let maximized = main.is_maximized().unwrap_or(false);
        if maximized {
            let _ = main.unmaximize();
            bring_to(hwnd, screen);
        }
        let place = bounds(hwnd).ok_or_else(|| "main window has no place".to_string())?;
        *BEFORE.lock().unwrap_or_else(|e| e.into_inner()) = Some(Before {
            place,
            screen,
            maximized,
            on_top: main.is_always_on_top().unwrap_or(false),
        });
        let _ = main.set_min_size(Some(LogicalSize::new(MAIN_MINIMUM.0, MAIN_MINIMUM.1)));
        // Nor can it be maximised, by a double click or by dragging it to the top.
        let _ = main.set_maximizable(false);
        main.set_always_on_top(true)
            .map_err(|e| format!("set_always_on_top: {e}"))?;
        open_on(hwnd, screen, MAIN_MINIMUM);
        let _ = main.set_focus();
        Ok(())
    })
    .await;
    if shrunk.is_err() {
        let _ = restore_main(app, active).await;
    }
    shrunk
}

pub(crate) async fn restore_main(app: &AppHandle, active: &AtomicBool) -> Result<(), String> {
    crate::window_placement::pause_for_transition(app, false);
    let Some(before) = BEFORE.lock().unwrap_or_else(|e| e.into_inner()).take() else {
        active.store(false, Ordering::SeqCst);
        return Ok(());
    };
    let restored = on_window_thread(app, "main", move |main, hwnd| {
        let on_top = before.on_top || crate::tray::always_on_top_pref();
        let _ = main.set_always_on_top(on_top);
        let _ = main.set_maximizable(true);
        let _ = main.unminimize();
        put(hwnd, before.place);
        let _ = main.set_min_size(Some(LogicalSize::new(960.0, 600.0)));
        // The screen it came from may be gone by now.
        rescue(hwnd);
        if before.maximized {
            bring_to(hwnd, before.screen);
            let _ = main.maximize();
        }
        let _ = main.set_focus();
        Ok(())
    })
    .await;
    active.store(false, Ordering::SeqCst);
    crate::window_placement::pause_for_transition(app, false);
    restored
}
