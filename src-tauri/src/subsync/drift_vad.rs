//! Speech timing for one short window of the playing source, sampled by the
//! subtitle drift monitor while playback continues.

use std::collections::HashMap;

use super::{extract, url_guard};

const MAX_WINDOW_SEC: f32 = 60.0;
const MIN_WINDOW_SEC: f32 = 1.0;
const MAX_START_SEC: f32 = 24.0 * 60.0 * 60.0;

fn bounded_window(start_sec: f32, len_sec: f32) -> Result<(f32, f32), String> {
    if !start_sec.is_finite() || !(0.0..=MAX_START_SEC).contains(&start_sec) {
        return Err("vad-window-start-invalid".into());
    }
    if !len_sec.is_finite() || len_sec < MIN_WINDOW_SEC {
        return Err("vad-window-length-invalid".into());
    }
    Ok((start_sec, len_sec.min(MAX_WINDOW_SEC)))
}

/// Returns speech intervals on the playback timeline (absolute seconds, not
/// relative to the window start), as `[start, end]` pairs.
#[tauri::command]
pub async fn vad_speech_window(
    url: String,
    headers: Option<HashMap<String, String>>,
    start_sec: f32,
    len_sec: f32,
    map_spec: Option<String>,
) -> Result<Vec<(f32, f32)>, String> {
    url_guard::validate_media_url(&url, true)?;
    let (start_sec, len_sec) = bounded_window(start_sec, len_sec)?;
    if !crate::transcode::ffmpeg_present() {
        return Err("ffmpeg-unavailable".into());
    }
    let map = url_guard::safe_map_spec(map_spec.as_deref());
    // Same detector as the initial sync, so drift is measured against the
    // speech timing that produced the applied offset.
    extract::speech_intervals_reference(
        &url,
        &headers.unwrap_or_default(),
        start_sec,
        len_sec,
        &map,
        false,
    )
    .await
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn keeps_a_normal_drift_window() {
        assert_eq!(bounded_window(120.0, 30.0), Ok((120.0, 30.0)));
        assert_eq!(bounded_window(0.0, 1.0), Ok((0.0, 1.0)));
    }

    #[test]
    fn caps_long_windows() {
        assert_eq!(bounded_window(10.0, 600.0), Ok((10.0, MAX_WINDOW_SEC)));
        assert_eq!(bounded_window(10.0, f32::MAX), Ok((10.0, MAX_WINDOW_SEC)));
    }

    #[test]
    fn rejects_invalid_starts_and_lengths() {
        assert!(bounded_window(-1.0, 30.0).is_err());
        assert!(bounded_window(f32::NAN, 30.0).is_err());
        assert!(bounded_window(f32::INFINITY, 30.0).is_err());
        assert!(bounded_window(MAX_START_SEC + 1.0, 30.0).is_err());
        assert!(bounded_window(10.0, 0.0).is_err());
        assert!(bounded_window(10.0, -5.0).is_err());
        assert!(bounded_window(10.0, f32::NAN).is_err());
        assert!(bounded_window(10.0, f32::INFINITY).is_err());
    }
}
