//! The two settings the torrent engine reads as it starts. The Tauri app reads them from its
//! settings file; here Swift owns the settings and passes them to `harbor_engine_start`.

use crate::host::AppHandle;

pub fn read_torrents_disabled(app: &AppHandle) -> bool {
    !app.config().torrents_enabled
}

pub fn read_defer_torrent_engine(app: &AppHandle) -> bool {
    app.config().defer_torrents
}
