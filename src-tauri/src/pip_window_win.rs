//! The detached picture-in-picture window on Windows. mpv draws in a child window, which moves
//! between Harbor's window and this one. mpv keeps decoding throughout; a second instance would
//! open the stream again and seek.

use tauri::{AppHandle, Manager, WebviewWindow, WindowEvent};
use windows::Win32::Foundation::{HWND, LPARAM, LRESULT, WPARAM};
use windows::Win32::UI::WindowsAndMessaging::SetParent;

use crate::mpv_window_win::{fill, video_children};
use crate::pip_win::{learn_shape, on_sizing, open_on, PIP_MINIMUM};
use crate::pip_window::PIP_LABEL;
use crate::windows_shell::frame::{cover_screen, on_window_thread, rescue, screen_of};

const SUBCLASS_ID: usize = 0x4842_5049;

pub(crate) fn handle(app: &AppHandle, label: &str) -> Result<HWND, String> {
    let window = app
        .get_webview_window(label)
        .ok_or_else(|| format!("{label} window missing"))?;
    window.hwnd().map_err(|e| format!("{label} hwnd: {e}"))
}

/// Called from a worker, never from the window thread: moving a window of mpv's waits for the
/// thread mpv made it on.
pub(crate) fn move_video(app: &AppHandle, from: &str, to: &str) -> Result<(), String> {
    let children = video_children(handle(app, from)?);
    if children.is_empty() {
        // On the way back playback may simply have ended.
        return if from == PIP_LABEL {
            Ok(())
        } else {
            Err("no video surface to move".to_string())
        };
    }
    let host = handle(app, to)?;
    for child in children {
        unsafe { SetParent(child, Some(host)) }.map_err(|e| format!("SetParent: {e}"))?;
    }
    fill(host);
    Ok(())
}

pub(crate) fn fill_window(app: &AppHandle, label: &str) -> Result<(), String> {
    fill(handle(app, label)?);
    Ok(())
}

/// Once for the window, right after it is made.
pub(crate) async fn prepare(app: &AppHandle, window: &WebviewWindow) -> Result<(), String> {
    let for_close = app.clone();
    window.on_window_event(move |event| {
        // Alt+F4. Windows would take mpv's window down with this one, and mpv with it.
        if let WindowEvent::CloseRequested { api, .. } = event {
            api.prevent_close();
            let app = for_close.clone();
            tauri::async_runtime::spawn(async move { close(&app).await });
        }
    });
    on_window_thread(app, PIP_LABEL, |_, hwnd| {
        use windows::Win32::UI::Shell::SetWindowSubclass;
        let installed = unsafe { SetWindowSubclass(hwnd, Some(subclass_proc), SUBCLASS_ID, 0) };
        if installed.as_bool() {
            Ok(())
        } else {
            Err("small window keeps no shape".to_string())
        }
    })
    .await
}

/// What the window's own Close button does: the video goes back and stops.
async fn close(app: &AppHandle) {
    if let Err(error) = crate::pip_window::pip_window_exit(app.clone(), app.state()).await {
        eprintln!("[harbor::pip] close: {error}");
    }
    let stop = vec![serde_json::Value::from("stop")];
    if let Err(error) = crate::mpv::mpv_command(app.state(), stop).await {
        eprintln!("[harbor::pip] stop: {error}");
    }
}

/// Opens in the corner of the screen Harbor is on, in the video's shape.
pub(crate) async fn place(app: &AppHandle, pip: &WebviewWindow) -> Result<(), String> {
    if pip.is_fullscreen().unwrap_or(false) {
        pip.set_fullscreen(false)
            .map_err(|e| format!("leave full screen: {e}"))?;
    }
    learn_shape(app).await;
    open(app).await
}

/// Also for right after the window is shown: on a screen of another scale than the one it was
/// on before, Windows may tell it so, and Tao change its size, only then.
pub(crate) async fn open(app: &AppHandle) -> Result<(), String> {
    let main = handle(app, "main")?.0 as isize;
    on_window_thread(app, PIP_LABEL, move |_, hwnd| {
        let screen = screen_of(HWND(main as *mut _)).ok_or_else(|| "no screen".to_string())?;
        open_on(hwnd, screen, PIP_MINIMUM);
        Ok(())
    })
    .await
}

unsafe extern "system" fn subclass_proc(
    hwnd: HWND,
    msg: u32,
    wparam: WPARAM,
    lparam: LPARAM,
    _id: usize,
    _data: usize,
) -> LRESULT {
    use windows::Win32::UI::Shell::{DefSubclassProc, RemoveWindowSubclass};
    use windows::Win32::UI::WindowsAndMessaging::{
        WM_DISPLAYCHANGE, WM_DPICHANGED, WM_NCDESTROY, WM_SIZING,
    };
    if msg == WM_SIZING && on_sizing(hwnd, PIP_MINIMUM, wparam, lparam) {
        return LRESULT(1);
    }
    let result = DefSubclassProc(hwnd, msg, wparam, lparam);
    match msg {
        WM_DISPLAYCHANGE => {
            rescue(hwnd);
            cover_screen(hwnd);
        }
        WM_DPICHANGED => cover_screen(hwnd),
        WM_NCDESTROY => {
            let _ = RemoveWindowSubclass(hwnd, Some(subclass_proc), SUBCLASS_ID);
        }
        _ => {}
    }
    result
}
