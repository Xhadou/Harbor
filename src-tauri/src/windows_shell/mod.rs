//! Windows parts of Harbor's main window that Tauri leaves to the app: a see-through web view,
//! a maximised size that keeps clear of the taskbar, coming to the front when asked, closing,
//! and the taskbar button's menu.

pub(crate) mod closing;
pub(crate) mod frame;
pub(crate) mod jump_list;
pub(crate) mod links;
pub(crate) mod maximize_button;
pub(crate) mod own_temp;
pub(crate) mod webview;

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::OnceLock;
use tauri::{AppHandle, Manager, WebviewWindow};
use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, WPARAM};
use windows::Win32::Graphics::Gdi::{
    GetMonitorInfoW, MonitorFromWindow, MONITORINFO, MONITOR_DEFAULTTONEAREST,
};

const MAIN_SUBCLASS_ID: usize = 0x4842_4D47;

/// Set while the person drags or resizes the main window.
pub(crate) static MAIN_IN_SIZE_MOVE: AtomicBool = AtomicBool::new(false);

// Maximised windows are clamped to the work area so they never cover the taskbar. Full screen
// must cover it, so the clamp is lifted meanwhile.
static CLAMP_TO_WORK_AREA: AtomicBool = AtomicBool::new(true);

static APP: OnceLock<AppHandle> = OnceLock::new();
static MINIMISED: AtomicBool = AtomicBool::new(false);

pub(crate) fn install(app: &AppHandle) {
    let _ = APP.set(app.clone());
    let Some(window) = app.get_webview_window("main") else {
        eprintln!("[harbor::windows] main window missing");
        return;
    };
    webview::make_transparent(&window);
    install_main_subclass(&window);
}

pub(crate) fn clamp_to_work_area(on: bool) {
    CLAMP_TO_WORK_AREA.store(on, Ordering::Relaxed);
}

pub(crate) fn force_show_foreground(window: &WebviewWindow) {
    use windows::Win32::UI::WindowsAndMessaging::{
        IsIconic, SetForegroundWindow, ShowWindow, SW_RESTORE, SW_SHOW,
    };
    let Ok(hwnd) = window.hwnd() else {
        return;
    };
    unsafe {
        let command = if IsIconic(hwnd).as_bool() {
            SW_RESTORE
        } else {
            SW_SHOW
        };
        let _ = ShowWindow(hwnd, command);
        let _ = SetForegroundWindow(hwnd);
    }
}

fn install_main_subclass(window: &WebviewWindow) {
    use windows::Win32::UI::Shell::SetWindowSubclass;
    let Ok(hwnd) = window.hwnd() else {
        eprintln!("[harbor::windows] main window has no handle");
        return;
    };
    let installed =
        unsafe { SetWindowSubclass(hwnd, Some(main_subclass_proc), MAIN_SUBCLASS_ID, 0) };
    if !installed.as_bool() {
        eprintln!("[harbor::windows] main window subclass failed");
    }
    // Windows tells only windows that asked about locking and unlocking.
    let asked = unsafe {
        use windows::Win32::System::RemoteDesktop::{
            WTSRegisterSessionNotification, NOTIFY_FOR_THIS_SESSION,
        };
        WTSRegisterSessionNotification(hwnd, NOTIFY_FOR_THIS_SESSION)
    };
    if let Err(error) = asked {
        eprintln!("[harbor::windows] no unlock notifications: {error}");
    }
}

unsafe extern "system" fn main_subclass_proc(
    hwnd: HWND,
    msg: u32,
    wparam: WPARAM,
    lparam: LPARAM,
    _id: usize,
    _data: usize,
) -> LRESULT {
    use windows::Win32::UI::Shell::DefSubclassProc;
    use windows::Win32::UI::WindowsAndMessaging::{
        WM_DISPLAYCHANGE, WM_DPICHANGED, WM_ENTERSIZEMOVE, WM_ERASEBKGND, WM_EXITSIZEMOVE,
        WM_GETMINMAXINFO, WM_NCACTIVATE, WM_NCDESTROY, WM_NCPAINT, WM_SHOWWINDOW, WM_SIZING,
    };
    match msg {
        WM_ENTERSIZEMOVE => MAIN_IN_SIZE_MOVE.store(true, Ordering::Relaxed),
        WM_EXITSIZEMOVE => {
            if MAIN_IN_SIZE_MOVE.swap(false, Ordering::Relaxed) {
                crate::window_placement::mark_user_placement_complete();
            }
        }
        WM_SHOWWINDOW if wparam.0 != 0 => {
            if let Some(app) = APP.get() {
                crate::window_placement::shown(app);
            }
        }
        WM_NCDESTROY => MAIN_IN_SIZE_MOVE.store(false, Ordering::Relaxed),
        WM_SIZING
            if APP.get().is_some_and(crate::pip::window_pip_is_active)
                && crate::pip_win::on_main_sizing(hwnd, wparam, lparam) =>
        {
            return LRESULT(1)
        }
        // Suppress repeated erases only during an interactive move or resize, where the web view
        // and mpv repaint asynchronously. Outside that loop Tao paints the black background
        // before transparent content appears.
        WM_ERASEBKGND if MAIN_IN_SIZE_MOVE.load(Ordering::Relaxed) => return LRESULT(1),
        _ => {}
    }
    let result = DefSubclassProc(hwnd, msg, wparam, lparam);
    if disturbs_video(msg, wparam) {
        if let Some(app) = APP.get() {
            crate::mpv_window_win::place_again_soon(app);
        }
    }
    match msg {
        WM_DISPLAYCHANGE | WM_DPICHANGED => frame::cover_screen(hwnd),
        WM_GETMINMAXINFO => limit_minimum(hwnd, lparam),
        _ => {}
    }
    if CLAMP_TO_WORK_AREA.load(Ordering::Relaxed) {
        match msg {
            WM_GETMINMAXINFO => clamp_maximised_size(hwnd, lparam),
            WM_NCPAINT | WM_NCACTIVATE => paint_main_taskbar_gap(hwnd),
            _ => {}
        }
    }
    result
}

/// Whether the video has to be placed again after this message, once things have settled.
fn disturbs_video(msg: u32, wparam: WPARAM) -> bool {
    use windows::Win32::UI::WindowsAndMessaging::{
        PBT_APMRESUMEAUTOMATIC, PBT_APMRESUMESUSPEND, SIZE_MINIMIZED, WM_DISPLAYCHANGE,
        WM_DPICHANGED, WM_POWERBROADCAST, WM_SIZE, WM_WTSSESSION_CHANGE, WTS_CONSOLE_CONNECT,
        WTS_REMOTE_CONNECT, WTS_SESSION_UNLOCK,
    };
    let detail = wparam.0 as u32;
    match msg {
        WM_DPICHANGED | WM_DISPLAYCHANGE => true,
        WM_POWERBROADCAST => matches!(detail, PBT_APMRESUMEAUTOMATIC | PBT_APMRESUMESUSPEND),
        // Another person's turn at the PC, or Remote Desktop, ends with a connect.
        WM_WTSSESSION_CHANGE => matches!(
            detail,
            WTS_SESSION_UNLOCK | WTS_CONSOLE_CONNECT | WTS_REMOTE_CONNECT
        ),
        WM_SIZE => {
            let minimised = detail == SIZE_MINIMIZED;
            let restored = MINIMISED.swap(minimised, Ordering::Relaxed) && !minimised;
            // mpv sizes its window after this one even while the picture floats elsewhere.
            restored || APP.get().is_some_and(crate::pip_window::is_active)
        }
        _ => false,
    }
}

/// The window's smallest size is set in the page's units, so on a small screen at 200% it can
/// be larger than the screen. Full screen would then hang over the edge.
unsafe fn limit_minimum(hwnd: HWND, lparam: LPARAM) {
    use windows::Win32::UI::WindowsAndMessaging::MINMAXINFO;
    let Some(screen) = frame::screen_of(hwnd) else {
        return;
    };
    let room = if frame::is_full_screen(hwnd) {
        screen.whole
    } else {
        screen.work
    };
    let least = &mut (*(lparam.0 as *mut MINMAXINFO)).ptMinTrackSize;
    least.x = least.x.min(room.w);
    least.y = least.y.min(room.h);
}

unsafe fn clamp_maximised_size(hwnd: HWND, lparam: LPARAM) {
    use windows::Win32::UI::WindowsAndMessaging::MINMAXINFO;
    let monitor = MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
    let mut info = MONITORINFO {
        cbSize: std::mem::size_of::<MONITORINFO>() as u32,
        ..Default::default()
    };
    if GetMonitorInfoW(monitor, &mut info).as_bool() {
        let limits = &mut *(lparam.0 as *mut MINMAXINFO);
        limits.ptMaxPosition.x = info.rcWork.left - info.rcMonitor.left;
        limits.ptMaxPosition.y = info.rcWork.top - info.rcMonitor.top;
        limits.ptMaxSize.x = info.rcWork.right - info.rcWork.left;
        limits.ptMaxSize.y = info.rcWork.bottom - info.rcWork.top;
    }
}

unsafe fn paint_main_taskbar_gap(hwnd: HWND) {
    use windows::Win32::Foundation::{POINT, RECT};
    use windows::Win32::Graphics::Gdi::{
        ClientToScreen, FillRect, GetStockObject, GetWindowDC, ReleaseDC, BLACK_BRUSH, HBRUSH,
    };
    use windows::Win32::UI::WindowsAndMessaging::{GetClientRect, GetWindowRect, IsZoomed};
    if !IsZoomed(hwnd).as_bool() {
        return;
    }
    let mut client = RECT::default();
    let mut outer = RECT::default();
    let mut origin = POINT::default();
    let mut monitor = MONITORINFO {
        cbSize: std::mem::size_of::<MONITORINFO>() as u32,
        ..Default::default()
    };
    if GetClientRect(hwnd, &mut client).is_err()
        || GetWindowRect(hwnd, &mut outer).is_err()
        || !ClientToScreen(hwnd, &mut origin).as_bool()
        || !GetMonitorInfoW(
            MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST),
            &mut monitor,
        )
        .as_bool()
    {
        return;
    }
    let work = monitor.rcWork;
    // Tao reserves one nonclient pixel for an auto-hidden taskbar. The WebView
    // cannot paint it. Own that strip's paint without changing its hit testing,
    // the client bounds, or the normal restored-window frame.
    if origin.x != work.left
        || origin.y != work.top
        || origin.x + client.right != work.right
        || origin.y + client.bottom != work.bottom - 1
        || outer.left > work.left
        || outer.right < work.right
        || outer.top > work.bottom - 1
        || outer.bottom < work.bottom
    {
        return;
    }
    let dc = GetWindowDC(Some(hwnd));
    if dc.0.is_null() {
        return;
    }
    let strip = RECT {
        left: work.left - outer.left,
        right: work.right - outer.left,
        top: work.bottom - 1 - outer.top,
        bottom: work.bottom - outer.top,
    };
    let brush = HBRUSH(GetStockObject(BLACK_BRUSH).0);
    let _ = FillRect(dc, &strip, brush);
    let _ = ReleaseDC(Some(hwnd), dc);
}
