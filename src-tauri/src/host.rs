//! What the helpers that both apps share use from the program they run in: here, Tauri.
//!
//! The native Mac app (`macos/HarborEngine`) compiles the same helper files against a `host` of
//! its own with these names, so they must not name `tauri` themselves: torrents, stream proxy,
//! downloads, casting, trailers, thumbnails and Discord presence.

use std::path::PathBuf;

#[allow(unused_imports)] // Android leaves out the desktop-only helpers.
pub(crate) use tauri::{async_runtime, command, ipc::Channel, AppHandle, Emitter, Manager, State};

/// True only for the native engine's tests: loopback servers, no public tracker or DHT.
pub(crate) fn stays_local(_app: &AppHandle) -> bool {
    false
}

/// Tauri ends the process, and its loops with it.
#[cfg(desktop)]
pub(crate) fn stopping(_app: &AppHandle) -> bool {
    false
}

/// The local file on screen, which must not be deleted.
#[cfg(desktop)]
pub(crate) async fn playing_file(app: &AppHandle) -> Result<Option<PathBuf>, String> {
    match app.try_state::<crate::mpv::MpvState>() {
        Some(state) => Ok(state.active_file_path().await?.map(PathBuf::from)),
        None => Ok(None),
    }
}

#[cfg(not(desktop))]
pub(crate) async fn playing_file(_app: &AppHandle) -> Result<Option<PathBuf>, String> {
    Ok(None)
}
