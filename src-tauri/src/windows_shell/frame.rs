//! Reading and setting a window's place in the screen's own pixels, for full screen and picture
//! in picture. Tauri sets places one property at a time and from another thread, which goes
//! wrong between screens of different scale. The arithmetic is in `window_rect.rs`.

use tauri::{AppHandle, Manager, WebviewWindow};
use windows::core::BOOL;
use windows::Win32::Foundation::{HWND, LPARAM, RECT};
use windows::Win32::Graphics::Gdi::{
    EnumDisplayMonitors, GetMonitorInfoW, MonitorFromWindow, HDC, HMONITOR, MONITORINFO,
    MONITOR_DEFAULTTONEAREST,
};
use windows::Win32::UI::HiDpi::{GetDpiForMonitor, MDT_EFFECTIVE_DPI};
use windows::Win32::UI::WindowsAndMessaging::{
    GetClientRect, GetWindowLongW, GetWindowRect, IsIconic, SetWindowPos, GWL_STYLE,
    SWP_NOACTIVATE, SWP_NOOWNERZORDER, SWP_NOZORDER, WS_CAPTION,
};

use crate::window_rect::{back_on_screen, on_other_screen, Rect};

#[derive(Clone, Copy, Debug)]
pub(crate) struct Screen {
    pub(crate) whole: Rect,
    /// What the taskbar leaves free.
    pub(crate) work: Rect,
    pub(crate) scale: f64,
}

impl From<RECT> for Rect {
    fn from(rect: RECT) -> Self {
        Self::from_edges(rect.left, rect.top, rect.right, rect.bottom)
    }
}

fn screen(monitor: HMONITOR) -> Option<Screen> {
    let mut info = MONITORINFO {
        cbSize: std::mem::size_of::<MONITORINFO>() as u32,
        ..Default::default()
    };
    if !unsafe { GetMonitorInfoW(monitor, &mut info) }.as_bool() {
        return None;
    }
    let (mut dpi, mut same) = (96, 96);
    if unsafe { GetDpiForMonitor(monitor, MDT_EFFECTIVE_DPI, &mut dpi, &mut same) }.is_err() {
        dpi = 96;
    }
    Some(Screen {
        whole: info.rcMonitor.into(),
        work: info.rcWork.into(),
        scale: f64::from(dpi) / 96.0,
    })
}

/// The screen most of the window is on, or the nearest one.
pub(crate) fn screen_of(hwnd: HWND) -> Option<Screen> {
    screen(unsafe { MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST) })
}

fn work_areas() -> Vec<Rect> {
    unsafe extern "system" fn collect(
        monitor: HMONITOR,
        _: HDC,
        _: *mut RECT,
        found: LPARAM,
    ) -> BOOL {
        if let Some(screen) = screen(monitor) {
            (*(found.0 as *mut Vec<Rect>)).push(screen.work);
        }
        BOOL(1)
    }
    let mut found: Vec<Rect> = Vec::new();
    let list = LPARAM(&mut found as *mut Vec<Rect> as isize);
    let _ = unsafe { EnumDisplayMonitors(None, None, Some(collect), list) };
    found
}

pub(crate) fn bounds(hwnd: HWND) -> Option<Rect> {
    let mut rect = RECT::default();
    unsafe { GetWindowRect(hwnd, &mut rect) }.ok()?;
    Some(rect.into())
}

/// How much wider and taller the window is than its inside.
pub(crate) fn border(hwnd: HWND) -> (i32, i32) {
    let mut inside = RECT::default();
    match (bounds(hwnd), unsafe { GetClientRect(hwnd, &mut inside) }) {
        (Some(outer), Ok(())) if inside.right > 0 && inside.bottom > 0 => {
            (outer.w - inside.right, outer.h - inside.bottom)
        }
        _ => (0, 0),
    }
}

/// Windows and Tao change the size of a window that arrives on a screen of another scale, so
/// one that is not where it should be afterwards is put there again.
pub(crate) fn put(hwnd: HWND, place: Rect) {
    for _ in 0..2 {
        if bounds(hwnd) == Some(place) {
            return;
        }
        let flags = SWP_NOZORDER | SWP_NOOWNERZORDER | SWP_NOACTIVATE;
        if let Err(error) =
            unsafe { SetWindowPos(hwnd, None, place.x, place.y, place.w, place.h, flags) }
        {
            eprintln!("[harbor::windows] window not placed: {error}");
            return;
        }
    }
}

/// Un-maximising takes a window back to the screen it was on before. This brings it to the one
/// it was maximised on.
pub(crate) fn bring_to(hwnd: HWND, screen: Screen) {
    let (Some(now), Some(place)) = (screen_of(hwnd), bounds(hwnd)) else {
        return;
    };
    if now.whole != screen.whole {
        put(hwnd, on_other_screen(place, now.work, screen.work));
    }
}

/// Tao takes the caption's style away for full screen and at no other time.
pub(crate) fn is_full_screen(hwnd: HWND) -> bool {
    let style = unsafe { GetWindowLongW(hwnd, GWL_STYLE) } as u32;
    style & WS_CAPTION.0 == 0
}

/// Makes a full-screen window fit its screen again. Tao does this only when the window gets to
/// another screen, not when its screen changes size or scale.
pub(crate) fn cover_screen(hwnd: HWND) {
    if unsafe { IsIconic(hwnd) }.as_bool() || !is_full_screen(hwnd) {
        return;
    }
    if let Some(screen) = screen_of(hwnd) {
        put(hwnd, screen.whole);
    }
}

/// Brings a window back whose screen was unplugged.
pub(crate) fn rescue(hwnd: HWND) {
    if unsafe { IsIconic(hwnd) }.as_bool() {
        return;
    }
    let Some(place) = bounds(hwnd) else { return };
    if let Some(visible) = back_on_screen(place, &work_areas()) {
        eprintln!("[harbor::windows] window was off every screen: {place:?} -> {visible:?}");
        put(hwnd, visible);
    }
}

/// Runs `work` for a window on the thread that owns it, so its steps are not mixed with
/// others, and waits for the answer. Not for use on that thread.
pub(crate) async fn on_window_thread<T: Send + 'static>(
    app: &AppHandle,
    label: &str,
    work: impl FnOnce(&WebviewWindow, HWND) -> Result<T, String> + Send + 'static,
) -> Result<T, String> {
    let window = app
        .get_webview_window(label)
        .ok_or_else(|| format!("{label} window missing"))?;
    let (tx, rx) = tokio::sync::oneshot::channel();
    app.run_on_main_thread(move || {
        let result = window
            .hwnd()
            .map_err(|e| format!("window handle: {e}"))
            .and_then(|hwnd| work(&window, hwnd));
        let _ = tx.send(result);
    })
    .map_err(|e| format!("window thread: {e}"))?;
    rx.await.map_err(|e| format!("window thread: {e}"))?
}
