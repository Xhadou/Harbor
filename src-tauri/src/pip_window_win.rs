//! Picture in picture on Windows: mpv draws in a child window, which moves between hosts.
//! mpv keeps decoding throughout; a second instance would open the stream again and seek.

use tauri::{AppHandle, Manager};
use windows::Win32::Foundation::HWND;
use windows::Win32::UI::WindowsAndMessaging::SetParent;

use crate::mpv_window_win::{fill, video_children};

fn window(app: &AppHandle, label: &str) -> Result<HWND, String> {
    let window = app
        .get_webview_window(label)
        .ok_or_else(|| format!("{label} window missing"))?;
    window.hwnd().map_err(|e| format!("{label} hwnd: {e}"))
}

pub(crate) fn move_video(app: &AppHandle, from: &str, to: &str) -> Result<(), String> {
    let children = video_children(window(app, from)?);
    if children.is_empty() {
        // On the way back playback may simply have ended.
        return if from == crate::pip_window::PIP_LABEL {
            Ok(())
        } else {
            Err("no video surface to move".to_string())
        };
    }
    let host = window(app, to)?;
    for child in children {
        unsafe { SetParent(child, Some(host)) }.map_err(|e| format!("SetParent: {e}"))?;
    }
    fill(host);
    Ok(())
}

pub(crate) fn fill_window(app: &AppHandle, label: &str) -> Result<(), String> {
    fill(window(app, label)?);
    Ok(())
}
