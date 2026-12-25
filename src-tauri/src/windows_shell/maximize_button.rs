//! Windows 11 opens its snap layouts over a window's maximise button, once the window says
//! where that is. The page draws the button and the web view takes every question about what
//! is under the pointer, so an invisible window of Harbor's own lies over the button and
//! answers. The page no longer hears of the pointer there and is told of it instead.

use std::cell::Cell;
use std::sync::OnceLock;

use serde::Deserialize;
use tauri::{AppHandle, Emitter, Manager, WebviewWindow};
use windows::core::w;
use windows::Win32::Foundation::{HINSTANCE, HWND, LPARAM, LRESULT, WPARAM};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::UI::Input::KeyboardAndMouse::{
    TrackMouseEvent, TME_LEAVE, TME_NONCLIENT, TRACKMOUSEEVENT,
};
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, GetClientRect, GetParent, IsZoomed, PostMessageW,
    RegisterClassW, SetWindowPos, ShowWindow, HTMAXBUTTON, HWND_TOP, SC_MAXIMIZE, SC_RESTORE,
    SWP_NOACTIVATE, SWP_SHOWWINDOW, SW_HIDE, WM_NCHITTEST, WM_NCLBUTTONDBLCLK, WM_NCLBUTTONDOWN,
    WM_NCLBUTTONUP, WM_NCMOUSEMOVE, WM_SYSCOMMAND, WNDCLASSW, WS_CHILD, WS_CLIPSIBLINGS,
};

/// Not in the metadata the `windows` crate is made from.
const WM_NCMOUSELEAVE: u32 = 0x02A2;
/// Sent to the page: `{ hovered, pressed }`.
const BUTTON_EVENT: &str = "harbor://maximize-button";

static APP: OnceLock<AppHandle> = OnceLock::new();

thread_local! {
    // Only the main thread, which owns the window, uses these.
    static COVER: Cell<Option<HWND>> = const { Cell::new(None) };
    static STATE: Cell<Pointer> = const { Cell::new(Pointer { hovered: false, pressed: false }) };
}

#[derive(Clone, Copy, PartialEq, serde::Serialize)]
struct Pointer {
    hovered: bool,
    pressed: bool,
}

/// In CSS pixels from the page's top left corner.
#[derive(Clone, Copy, Deserialize)]
pub(crate) struct ButtonRect {
    x: f64,
    y: f64,
    width: f64,
    height: f64,
}

/// The page's own size in CSS pixels, which says how large one of them is.
#[derive(Clone, Copy, Deserialize)]
pub(crate) struct PageSize {
    width: f64,
    height: f64,
}

/// The button in whole pixels of the window: x, y, width, height.
fn cover_rect(
    rect: ButtonRect,
    page: PageSize,
    client: (i32, i32),
) -> Option<(i32, i32, i32, i32)> {
    let (across, down) = (
        f64::from(client.0) / page.width,
        f64::from(client.1) / page.height,
    );
    let edges = [
        rect.x * across,
        rect.y * down,
        (rect.x + rect.width) * across,
        (rect.y + rect.height) * down,
    ];
    if edges.iter().any(|edge| !edge.is_finite()) {
        return None;
    }
    let [left, top, right, bottom] = edges.map(|edge| edge.round() as i32);
    (right > left && bottom > top).then_some((left, top, right - left, bottom - top))
}

#[tauri::command]
pub(crate) fn windows_maximize_button_set(
    window: WebviewWindow,
    rect: Option<ButtonRect>,
    page: Option<PageSize>,
) -> Result<(), String> {
    if window.label() != "main" {
        return Err("only the main window has this button".to_string());
    }
    let app = window.app_handle().clone();
    let _ = APP.set(app.clone());
    // Windows takes calls about a window only from the thread that made it.
    app.run_on_main_thread(move || {
        if let Err(error) = place(&window, rect, page) {
            eprintln!("[harbor::windows] maximise button: {error}");
        }
    })
    .map_err(|e| e.to_string())
}

fn place(
    window: &WebviewWindow,
    rect: Option<ButtonRect>,
    page: Option<PageSize>,
) -> Result<(), String> {
    let parent = window.hwnd().map_err(|e| e.to_string())?;
    let mut client = Default::default();
    unsafe { GetClientRect(parent, &mut client) }.map_err(|e| e.to_string())?;
    let client = (client.right, client.bottom);
    let wanted = match (rect, page) {
        (Some(rect), Some(page)) => cover_rect(rect, page, client),
        _ => None,
    };
    let Some((x, y, width, height)) = wanted else {
        if let Some(cover) = COVER.get() {
            unsafe {
                let _ = ShowWindow(cover, SW_HIDE);
            }
            tell(Pointer {
                hovered: false,
                pressed: false,
            });
        }
        return Ok(());
    };
    let cover = match COVER.get() {
        Some(cover) => cover,
        None => {
            let cover = create(parent).map_err(|e| e.to_string())?;
            COVER.set(Some(cover));
            cover
        }
    };
    unsafe {
        SetWindowPos(
            cover,
            Some(HWND_TOP),
            x,
            y,
            width,
            height,
            SWP_NOACTIVATE | SWP_SHOWWINDOW,
        )
    }
    .map_err(|e| e.to_string())
}

/// A window that never paints, so what the web view draws stays in sight.
fn create(parent: HWND) -> windows::core::Result<HWND> {
    let class = w!("HarborMaximizeButton");
    unsafe {
        let instance = HINSTANCE(GetModuleHandleW(None)?.0);
        RegisterClassW(&WNDCLASSW {
            lpfnWndProc: Some(cover_proc),
            hInstance: instance,
            lpszClassName: class,
            ..Default::default()
        });
        CreateWindowExW(
            Default::default(),
            class,
            w!(""),
            WS_CHILD | WS_CLIPSIBLINGS,
            0,
            0,
            0,
            0,
            Some(parent),
            None,
            Some(instance),
            None,
        )
    }
}

fn tell(now: Pointer) {
    if STATE.replace(now) == now {
        return;
    }
    if let Some(app) = APP.get() {
        let _ = app.emit_to("main", BUTTON_EVENT, now);
    }
}

unsafe extern "system" fn cover_proc(
    hwnd: HWND,
    msg: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    let before = STATE.get();
    match msg {
        WM_NCHITTEST => return LRESULT(HTMAXBUTTON as isize),
        WM_NCMOUSEMOVE if !before.hovered => {
            tell(Pointer {
                hovered: true,
                ..before
            });
            let _ = TrackMouseEvent(&mut TRACKMOUSEEVENT {
                cbSize: std::mem::size_of::<TRACKMOUSEEVENT>() as u32,
                dwFlags: TME_LEAVE | TME_NONCLIENT,
                hwndTrack: hwnd,
                dwHoverTime: 0,
            });
        }
        WM_NCMOUSELEAVE => tell(Pointer {
            hovered: false,
            pressed: false,
        }),
        // Handled here, or Windows would draw a button of its own while it is held.
        WM_NCLBUTTONDOWN | WM_NCLBUTTONDBLCLK => {
            tell(Pointer {
                hovered: true,
                pressed: true,
            });
            return LRESULT(0);
        }
        WM_NCLBUTTONUP => {
            tell(Pointer {
                pressed: false,
                ..before
            });
            if before.pressed {
                toggle(hwnd);
            }
            return LRESULT(0);
        }
        _ => {}
    }
    DefWindowProcW(hwnd, msg, wparam, lparam)
}

unsafe fn toggle(cover: HWND) {
    let Ok(window) = GetParent(cover) else {
        return;
    };
    let command = if IsZoomed(window).as_bool() {
        SC_RESTORE
    } else {
        SC_MAXIMIZE
    };
    let _ = PostMessageW(
        Some(window),
        WM_SYSCOMMAND,
        WPARAM(command as usize),
        LPARAM(0),
    );
}

#[cfg(test)]
mod tests {
    use super::*;

    const BUTTON: ButtonRect = ButtonRect {
        x: 1188.0,
        y: 0.0,
        width: 46.0,
        height: 32.0,
    };

    #[test]
    fn the_cover_lies_on_the_button_at_every_scale() {
        let page = PageSize {
            width: 1280.0,
            height: 800.0,
        };
        for (scale, wanted) in [
            (1.0, (1188, 0, 46, 32)),
            (1.25, (1485, 0, 58, 40)),
            (1.5, (1782, 0, 69, 48)),
            (2.0, (2376, 0, 92, 64)),
        ] {
            let client = ((1280.0 * scale) as i32, (800.0 * scale) as i32);
            assert_eq!(cover_rect(BUTTON, page, client), Some(wanted), "{scale}");
        }
    }

    #[test]
    fn a_page_without_a_size_or_a_button_gets_no_cover() {
        let none = PageSize {
            width: 0.0,
            height: 0.0,
        };
        assert_eq!(cover_rect(BUTTON, none, (1280, 800)), None);
        let page = PageSize {
            width: 1280.0,
            height: 800.0,
        };
        let empty = ButtonRect {
            width: 0.0,
            ..BUTTON
        };
        assert_eq!(cover_rect(empty, page, (1280, 800)), None);
    }
}
