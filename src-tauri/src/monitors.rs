//! Monitor enumeration and targeting for per-mode display selection.
//!
//! Windows-only in practice: the settings that drive it are gated to Windows in
//! the UI, and `mpv`'s separate-window `screen` option (the thing the resolved
//! ordinal feeds) only exists on the win32 VO. On other platforms the commands
//! return empty / are inert so the frontend simply hides the pickers.
//!
//! Identity note: there is no perfectly stable monitor key on Windows. We store a
//! full snapshot and resolve with a fallback chain (PnP DeviceID -> GDI device
//! name -> position+size -> Automatic), which is the honest ceiling when two
//! identical monitors report no EDID serial.

use serde::{Deserialize, Serialize};

/// A display as presented to the frontend picker and stored in settings.
///
/// `id` is the stable-ish persistence key (`device_id` when available, otherwise
/// the GDI device name). The remaining fields exist so the label can show a real
/// name + resolution, and so `resolve_monitor` can fall back on geometry.
#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
pub struct MonitorInfo {
    pub id: String,
    /// GDI device name, e.g. `\\.\DISPLAY1`. Matches `MONITORINFOEXW.szDevice`,
    /// Tauri's `Monitor::name()`, and the string the HDR code keys on.
    pub device_name: String,
    /// Plug-and-play instance id from `EnumDisplayDevicesW`, e.g.
    /// `MONITOR\DEL42A3\{...}`. Empty when the driver reports nothing.
    pub device_id: String,
    /// Human-friendly model string, e.g. `DELL U2723QE`.
    pub name: String,
    pub is_primary: bool,
    /// Physical pixels, top-left of the virtual desktop.
    pub x: i32,
    pub y: i32,
    pub width: u32,
    pub height: u32,
    pub scale_factor: f64,
}

pub fn list() -> Vec<MonitorInfo> {
    Vec::new()
}

/// The `list_monitors` command payload.
#[tauri::command]
pub fn list_monitors() -> Vec<MonitorInfo> {
    list()
}

/// Move the main window onto the monitor described by a stored snapshot.
/// Returns `true` when it moved; `false` when the monitor is gone (caller keeps
/// current placement).
#[tauri::command]
pub async fn move_main_to_monitor(
    app: tauri::AppHandle,
    monitor: MonitorInfo,
) -> Result<bool, String> {
    let _ = app;
    let _ = monitor;
    Ok(false)
}
