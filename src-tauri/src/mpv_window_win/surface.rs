use std::sync::atomic::{AtomicUsize, Ordering};
use std::sync::Mutex;
use std::time::Duration;

use tauri::{AppHandle, Manager};
use windows::core::BOOL;
use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, RECT, WPARAM};
use windows::Win32::UI::WindowsAndMessaging::{
    EnumChildWindows, GetClassNameW, GetClientRect, IsIconic, SetWindowPos, HWND_BOTTOM,
    SET_WINDOW_POS_FLAGS, SWP_HIDEWINDOW, SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOSIZE, SWP_SHOWWINDOW,
};

use super::{child_rect, surface_is_hidden};
use crate::mpv::MpvGeometry;

const GUARD_SUBCLASS_ID: usize = 0xA1B2_C3D5;
const INSTALL_GUARD: u32 = 0x8000 + 0x374;

/// The box the page asked for last, kept to place the video again without the page.
static LAST_BOX: Mutex<Option<MpvGeometry>> = Mutex::new(None);
/// The video window that was handled last, so a new one is announced and guarded once.
static KNOWN_WINDOW: Mutex<Option<isize>> = Mutex::new(None);
static PLACE_AGAIN_TURN: AtomicUsize = AtomicUsize::new(0);
/// Counts mpv sessions, so waiting for one's window stops when the next begins.
static SESSION: AtomicUsize = AtomicUsize::new(0);

pub(crate) fn main_hwnd(app: &AppHandle) -> Option<isize> {
    let hwnd = app.get_webview_window("main")?.hwnd().ok()?;
    Some(hwnd.0 as isize)
}

fn main_window(app: &AppHandle) -> Result<HWND, String> {
    main_hwnd(app)
        .map(|raw| HWND(raw as *mut _))
        .ok_or_else(|| "main window missing".to_string())
}

/// mpv may recreate its window when the video output restarts, so it is looked up each time.
pub(crate) fn video_children(parent: HWND) -> Vec<HWND> {
    unsafe extern "system" fn collect(hwnd: HWND, found: LPARAM) -> BOOL {
        let mut class = [0u16; 64];
        let length = GetClassNameW(hwnd, &mut class).max(0) as usize;
        let class = String::from_utf16_lossy(&class[..length]);
        if class == "mpv" || class.starts_with("mpv ") {
            (*(found.0 as *mut Vec<HWND>)).push(hwnd);
        }
        BOOL(1)
    }
    let mut found: Vec<HWND> = Vec::new();
    unsafe {
        let _ = EnumChildWindows(
            Some(parent),
            Some(collect),
            LPARAM(&mut found as *mut Vec<HWND> as isize),
        );
    }
    found
}

pub(crate) fn has_video(app: &AppHandle) -> bool {
    main_window(app).is_ok_and(|main| !video_children(main).is_empty())
}

fn client_size(hwnd: HWND) -> (i32, i32) {
    let mut client = RECT::default();
    match unsafe { GetClientRect(hwnd, &mut client) } {
        Ok(()) => (client.right, client.bottom),
        Err(_) => (0, 0),
    }
}

/// Puts the video where the page wants it, below the web view.
pub(crate) fn place(app: &AppHandle, css: MpvGeometry) -> Result<(), String> {
    *LAST_BOX.lock().unwrap_or_else(|e| e.into_inner()) = Some(css);
    let parent = main_window(app)?;
    let (client_w, client_h) = client_size(parent);
    // A minimised window has no usable size; the video keeps the one it had.
    if surface_is_hidden(unsafe { IsIconic(parent) }.as_bool(), client_w, client_h) {
        return Ok(());
    }
    let children = video_children(parent);
    let Some((&video, leftovers)) = children.split_first() else {
        return Err("Native video window is not ready".to_string());
    };
    for &leftover in leftovers {
        restack(leftover, SWP_HIDEWINDOW);
    }
    prepare(video);
    let (x, y, width, height) = child_rect(&css, f64::from(client_w), f64::from(client_h));
    show_at(video, x, y, width, height);
    Ok(())
}

/// Stretches the video over the whole of `host`, for picture in picture.
pub(crate) fn fill(host: HWND) {
    let (width, height) = client_size(host);
    for video in video_children(host) {
        show_at(video, 0, 0, width.max(1), height.max(1));
    }
}

fn show_at(video: HWND, x: i32, y: i32, width: i32, height: i32) {
    use windows::Win32::Graphics::Gdi::{
        RedrawWindow, RDW_ALLCHILDREN, RDW_INVALIDATE, RDW_UPDATENOW,
    };
    unsafe {
        // mpv resizes its window along with the parent, so the box is applied again even when
        // it is the same as last time.
        let _ = SetWindowPos(
            video,
            Some(HWND_BOTTOM),
            x,
            y,
            width,
            height,
            SWP_NOACTIVATE | SWP_SHOWWINDOW,
        );
        let _ = RedrawWindow(
            Some(video),
            None,
            None,
            RDW_INVALIDATE | RDW_UPDATENOW | RDW_ALLCHILDREN,
        );
    }
}

fn restack(video: HWND, extra: SET_WINDOW_POS_FLAGS) {
    let flags = SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE | extra;
    unsafe {
        let _ = SetWindowPos(video, Some(HWND_BOTTOM), 0, 0, 0, 0, flags);
    }
}

pub(crate) fn set_visible(app: &AppHandle, visible: bool) -> Result<(), String> {
    let change = if visible {
        SWP_SHOWWINDOW
    } else {
        SWP_HIDEWINDOW
    };
    for video in video_children(main_window(app)?) {
        restack(video, change);
    }
    Ok(())
}

pub(crate) fn force_below(app: &AppHandle) -> Result<(), String> {
    for video in video_children(main_window(app)?) {
        restack(video, SET_WINDOW_POS_FLAGS(0));
    }
    Ok(())
}

/// Forgets the video that has ended.
pub(crate) fn reset() {
    *LAST_BOX.lock().unwrap_or_else(|e| e.into_inner()) = None;
    *KNOWN_WINDOW.lock().unwrap_or_else(|e| e.into_inner()) = None;
    SESSION.fetch_add(1, Ordering::SeqCst);
}

/// Places the video again after Windows changed something under it: another display scale,
/// another set of displays, waking up, unlocking, or coming back from the taskbar. Windows
/// sends these in bursts and the page lays itself out in between, so it waits a moment, and a
/// late second pass catches displays that wake slowly.
pub(crate) fn place_again_soon(app: &AppHandle) {
    let turn = PLACE_AGAIN_TURN.fetch_add(1, Ordering::SeqCst) + 1;
    let app = app.clone();
    tauri::async_runtime::spawn(async move {
        for wait in [150, 1200] {
            tokio::time::sleep(Duration::from_millis(wait)).await;
            if PLACE_AGAIN_TURN.load(Ordering::SeqCst) != turn {
                return;
            }
            place_again(&app);
        }
    });
}

/// mpv opens its window a moment after it starts, above the web view. It goes below as soon as
/// it is there, also when the page asked for its place too early.
pub(crate) fn place_when_ready(app: &AppHandle) {
    let session = SESSION.fetch_add(1, Ordering::SeqCst) + 1;
    let app = app.clone();
    tauri::async_runtime::spawn(async move {
        for _ in 0..500 {
            if SESSION.load(Ordering::SeqCst) != session {
                return;
            }
            if has_video(&app) {
                let _ = install_size_guard(&app);
                let _ = force_below(&app);
                place_again(&app);
                return;
            }
            tokio::time::sleep(Duration::from_millis(20)).await;
        }
        eprintln!("[harbor::mpv] no video window appeared");
    });
}

fn place_again(app: &AppHandle) {
    if crate::pip_window::is_active(app) {
        let _ = crate::pip_window_win::fill_window(app, crate::pip_window::PIP_LABEL);
        return;
    }
    let last = *LAST_BOX.lock().unwrap_or_else(|e| e.into_inner());
    if let Some(css) = last {
        if let Err(error) = place(app, css) {
            eprintln!("[harbor::mpv] video not placed again: {error}");
        }
    }
}

fn install_size_guard(app: &AppHandle) -> Result<(), String> {
    let video = *video_children(main_window(app)?)
        .first()
        .ok_or_else(|| "Native video window is not ready".to_string())?;
    prepare(video);
    Ok(())
}

/// Done once for each window mpv makes. The guard's message crosses to mpv's video thread, so
/// it must not be sent on every frame of a resize.
fn prepare(video: HWND) {
    use windows::Win32::UI::WindowsAndMessaging::{
        GetWindowLongW, SetWindowLongW, GWL_EXSTYLE, WS_EX_TRANSPARENT,
    };
    let key = video.0 as isize;
    {
        let mut known = KNOWN_WINDOW.lock().unwrap_or_else(|e| e.into_inner());
        if *known == Some(key) {
            return;
        }
        *known = Some(key);
    }
    eprintln!("[harbor::mpv] video window {key:#x}");
    unsafe {
        let style = GetWindowLongW(video, GWL_EXSTYLE);
        let wanted = style | WS_EX_TRANSPARENT.0 as i32;
        if wanted != style {
            SetWindowLongW(video, GWL_EXSTYLE, wanted);
        }
    }
    if let Err(error) = guard(video) {
        eprintln!("[harbor::mpv] {error}");
    }
}

unsafe extern "system" fn guard_proc(
    hwnd: HWND,
    msg: u32,
    wparam: WPARAM,
    lparam: LPARAM,
    _id: usize,
    _data: usize,
) -> LRESULT {
    use windows::Win32::UI::Shell::{DefSubclassProc, RemoveWindowSubclass};
    use windows::Win32::UI::WindowsAndMessaging::{
        GetParent, HTTRANSPARENT, WM_APPCOMMAND, WM_NCDESTROY, WM_NCHITTEST, WM_SIZE,
    };
    match msg {
        INSTALL_GUARD => return LRESULT(1),
        // The controls in the web view get the pointer, and Harbor gets the media keys.
        WM_NCHITTEST => return LRESULT(HTTRANSPARENT as isize),
        WM_APPCOMMAND => return LRESULT(1),
        // mpv follows its parent with SWP_NOSENDCHANGING, which bypasses
        // WM_WINDOWPOSCHANGING. Windows may shrink the hidden window, but a minimised size
        // never reaches mpv's renderer. Restoring sends a usable one.
        WM_SIZE => {
            if let Ok(parent) = GetParent(hwnd) {
                let mut client = RECT::default();
                if GetClientRect(parent, &mut client).is_ok()
                    && surface_is_hidden(IsIconic(parent).as_bool(), client.right, client.bottom)
                {
                    return LRESULT(0);
                }
            }
        }
        WM_NCDESTROY => {
            let _ = RemoveWindowSubclass(hwnd, Some(guard_proc), GUARD_SUBCLASS_ID);
        }
        _ => {}
    }
    DefSubclassProc(hwnd, msg, wparam, lparam)
}

/// A subclass can only be added on the thread that owns the window, which is mpv's. A hook on
/// that thread adds it while a message of ours is delivered there, and is removed before this
/// returns. Neither callback calls mpv: that would deadlock with its video thread.
fn guard(video: HWND) -> Result<(), String> {
    use windows::Win32::UI::Shell::SetWindowSubclass;
    use windows::Win32::UI::WindowsAndMessaging::{
        CallNextHookEx, GetWindowThreadProcessId, SendMessageW, SetWindowsHookExW,
        UnhookWindowsHookEx, CWPSTRUCT, WH_CALLWNDPROC,
    };
    unsafe extern "system" fn install_hook(code: i32, wparam: WPARAM, lparam: LPARAM) -> LRESULT {
        if code >= 0 {
            let message = &*(lparam.0 as *const CWPSTRUCT);
            if message.message == INSTALL_GUARD {
                let _ = SetWindowSubclass(message.hwnd, Some(guard_proc), GUARD_SUBCLASS_ID, 0);
            }
        }
        CallNextHookEx(None, code, wparam, lparam)
    }
    unsafe {
        if SendMessageW(video, INSTALL_GUARD, None, None).0 == 1 {
            return Ok(());
        }
        let thread = GetWindowThreadProcessId(video, None);
        let hook = SetWindowsHookExW(WH_CALLWNDPROC, Some(install_hook), None, thread)
            .map_err(|e| format!("video size guard hook: {e}"))?;
        let installed = SendMessageW(video, INSTALL_GUARD, None, None).0 == 1;
        let _ = UnhookWindowsHookEx(hook);
        if !installed {
            return Err("video size guard was not installed".to_string());
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    // Requires a Windows desktop and the bundled libmpv. Exercises mpv's own
    // parent hook, not just Harbor's geometry predicate.
    #[test]
    #[ignore = "opens a native window and plays a generated test pattern"]
    fn native_mpv_keeps_surface_through_minimize_and_restores() {
        use windows::core::w;
        use windows::Win32::Foundation::RECT;
        use windows::Win32::UI::WindowsAndMessaging::{
            CreateWindowExW, DestroyWindow, DispatchMessageW, FindWindowExW, GetClientRect,
            PeekMessageW, ShowWindow, TranslateMessage, MSG, PM_REMOVE, SW_MINIMIZE, SW_RESTORE,
            SW_SHOW, WS_OVERLAPPEDWINDOW,
        };
        fn pump(ms: u64) {
            let until = std::time::Instant::now() + std::time::Duration::from_millis(ms);
            while std::time::Instant::now() < until {
                unsafe {
                    let mut msg = MSG::default();
                    while PeekMessageW(&mut msg, None, 0, 0, PM_REMOVE).as_bool() {
                        let _ = TranslateMessage(&msg);
                        DispatchMessageW(&msg);
                    }
                }
                std::thread::sleep(std::time::Duration::from_millis(5));
            }
        }
        unsafe {
            let parent = CreateWindowExW(
                Default::default(),
                w!("STATIC"),
                w!("Harbor mpv minimize regression"),
                WS_OVERLAPPEDWINDOW,
                100,
                100,
                960,
                600,
                None,
                None,
                None,
                None,
            )
            .unwrap();
            let _ = ShowWindow(parent, SW_SHOW);
            let mpv = libmpv2::Mpv::with_initializer(|init| {
                init.set_property("wid", (parent.0 as isize).to_string())?;
                init.set_property("vo", "gpu-next")?;
                init.set_property("gpu-api", "d3d11")?;
                init.set_property("ao", "null")?;
                init.set_property("idle", "yes")?;
                init.set_property("force-window", "yes")
            })
            .unwrap();
            let result = (|| -> Result<(), String> {
                mpv.command("loadfile", &["av://lavfi:testsrc=size=320x180:rate=24"])
                    .map_err(|e| e.to_string())?;
                pump(1500);
                let child = FindWindowExW(Some(parent), None, w!("mpv"), None)
                    .map_err(|e| e.to_string())?;
                let size = || -> Result<(i32, i32), String> {
                    let mut rc = RECT::default();
                    GetClientRect(child, &mut rc).map_err(|e| e.to_string())?;
                    Ok((rc.right, rc.bottom))
                };
                let full = size()?;
                // Establish that the bundled mpv really takes the bypass path.
                let _ = ShowWindow(parent, SW_MINIMIZE);
                pump(500);
                let unguarded = size()?;
                if unguarded == full {
                    return Err("control did not reproduce mpv's parent resize".into());
                }
                let _ = ShowWindow(parent, SW_RESTORE);
                pump(500);
                super::guard(child)?;
                let restored = size()?;
                let render_size = || -> Result<(i64, i64), String> {
                    Ok((
                        mpv.get_property::<i64>("osd-width")
                            .map_err(|e| e.to_string())?,
                        mpv.get_property::<i64>("osd-height")
                            .map_err(|e| e.to_string())?,
                    ))
                };
                let render_restored = render_size()?;
                let before = mpv
                    .get_property::<f64>("time-pos")
                    .map_err(|e| e.to_string())?;
                for _ in 0..3 {
                    let _ = ShowWindow(parent, SW_MINIMIZE);
                    pump(500);
                    if render_size()? != render_restored {
                        return Err(format!(
                            "guarded renderer resize: {:?} != {render_restored:?}",
                            render_size()?
                        ));
                    }
                    let _ = ShowWindow(parent, SW_RESTORE);
                    pump(500);
                    if size()? != restored {
                        return Err("surface did not restore".into());
                    }
                }
                let after = mpv
                    .get_property::<f64>("time-pos")
                    .map_err(|e| e.to_string())?;
                if after <= before + 1.0 {
                    return Err("playback clock stopped".into());
                }
                println!("native mpv: unguarded={unguarded:?}, guarded={restored:?}, playback advanced {:.2}s", after - before);
                Ok(())
            })();
            let _ = mpv.command("quit", &[]);
            drop(mpv);
            let _ = DestroyWindow(parent);
            result.unwrap();
        }
    }
}
