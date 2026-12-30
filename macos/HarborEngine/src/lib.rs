//! Harbor's Rust helpers for the native Mac app, behind a small C interface
//! (`macos/Harbor/Sources/CHarborEngine/harbor_engine.h`).
//!
//! The helpers are the Tauri app's own files, compiled from `src-tauri/src` and not copied. They
//! reach the program around them only through `crate::host`: Tauri there, `host.rs` here. Three
//! more modules have a version on each side: `settings_store`, `trailer_sidecar` and `host`.

/// Takes the place of the standard macro in every module below, so no helper writes an
/// unredacted line: see `note.rs`.
macro_rules! eprintln {
    ($($arg:tt)*) => {
        if $crate::note::enabled() {
            $crate::note::write(&format!($($arg)*))
        }
    };
}

mod commands;
mod engine;
mod ffi;
mod host;
mod note;
mod settings_store;
mod trailer_sidecar;

// Some of what these files hold is only called by the Tauri app.
#[allow(dead_code)]
#[path = "../../../src-tauri/src"]
mod shared {
    pub mod airplay;
    pub mod binary_lookup;
    pub mod cast;
    pub mod cast_hls;
    pub mod cast_server;
    pub mod cast_subs;
    pub mod discord_rp;
    pub mod dlna;
    pub mod download;
    pub mod download_file_policy;
    pub mod download_files;
    pub mod http_redirect;
    pub mod indexed_mkv_subtitles;
    pub mod log_privacy;
    pub mod mpv_http;
    pub mod playback_redirect;
    pub mod proc_guard;
    pub mod process_output;
    pub mod roku;
    pub mod stream_proxy;
    pub mod sub_extract;
    pub mod subsync;
    pub mod thumbs;
    pub mod torrent_engine;
    pub mod trailer;
    pub mod transcode;
    pub mod usage;
    pub mod ytdlp_unpacked;
    pub mod ytdlp_update;
}
pub(crate) use shared::*;

pub use ffi::*;
