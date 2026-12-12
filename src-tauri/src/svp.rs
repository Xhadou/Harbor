// SVP frame interpolation drives a native SVP install through VapourSynth, which this
// build does not support. The commands stay registered so the settings page can ask.
const UNSUPPORTED: &str = "SVP integration is not available on macOS";

#[derive(serde::Serialize)]
pub struct SvpStatus {
    supported: bool,
    reason: Option<String>,
    installed: bool,
    ready: bool,
    loadable: Option<bool>,
    load_error: Option<String>,
}

#[tauri::command]
pub fn svp_status() -> SvpStatus {
    SvpStatus {
        supported: false,
        reason: Some(UNSUPPORTED.to_string()),
        installed: false,
        ready: false,
        loadable: None,
        load_error: None,
    }
}

#[tauri::command]
pub fn svp_launch() -> Result<(), String> {
    Err(UNSUPPORTED.to_string())
}

#[tauri::command]
pub fn svp_ensure_running() -> Result<bool, String> {
    Err(UNSUPPORTED.to_string())
}

#[tauri::command]
pub fn svp_apply(_target_fps: String) -> Result<String, String> {
    Err(UNSUPPORTED.to_string())
}
