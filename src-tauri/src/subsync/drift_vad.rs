//! Speech timing for one short window of the playing source, sampled by the
//! subtitle drift monitor while playback continues.

use std::collections::HashMap;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use super::{extract, url_guard};

const MAX_WINDOW_SEC: f32 = 60.0;
const MIN_WINDOW_SEC: f32 = 1.0;
const MAX_START_SEC: f32 = 24.0 * 60.0 * 60.0;
const SAMPLE_TIMEOUT_SECS: u64 = 30;

static SAMPLING: AtomicBool = AtomicBool::new(false);

struct SampleSlot<'a>(&'a AtomicBool);

impl<'a> SampleSlot<'a> {
    fn acquire(flag: &'a AtomicBool) -> Option<Self> {
        (!flag.swap(true, Ordering::SeqCst)).then_some(SampleSlot(flag))
    }
}

impl Drop for SampleSlot<'_> {
    fn drop(&mut self) {
        self.0.store(false, Ordering::SeqCst);
    }
}

/// The initial `sync_subtitle` reads the playing http(s) source with no host
/// policy, so LAN servers and the local torrent stream on 127.0.0.1 must pass
/// here too. Drift sampling only ever needs the network stream, so file paths
/// and every other scheme or ffmpeg protocol are refused.
fn drift_source(url: &str) -> Result<(), String> {
    let lower = url.trim().to_ascii_lowercase();
    let rest = lower
        .strip_prefix("http://")
        .or_else(|| lower.strip_prefix("https://"))
        .ok_or("scheme-not-allowed")?;
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    if authority.rsplit('@').next().unwrap_or("").is_empty() {
        return Err("no-host".into());
    }
    Ok(())
}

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
#[crate::host::command]
pub async fn vad_speech_window(
    url: String,
    headers: Option<HashMap<String, String>>,
    start_sec: f32,
    len_sec: f32,
    map_spec: Option<String>,
) -> Result<Vec<(f32, f32)>, String> {
    drift_source(&url)?;
    let (start_sec, len_sec) = bounded_window(start_sec, len_sec)?;
    if !crate::transcode::ffmpeg_present() {
        return Err("ffmpeg-unavailable".into());
    }
    let Some(_slot) = SampleSlot::acquire(&SAMPLING) else {
        return Err("vad-sample-busy".into());
    };
    let map = url_guard::safe_map_spec(map_spec.as_deref());
    // Same detector as the initial sync, so drift is measured against the
    // speech timing that produced the applied offset. Its ffmpeg children are
    // spawned with kill_on_drop, so the timeout also ends the process.
    tokio::time::timeout(
        Duration::from_secs(SAMPLE_TIMEOUT_SECS),
        extract::speech_intervals_reference(
            &url,
            &headers.unwrap_or_default(),
            start_sec,
            len_sec,
            &map,
            false,
        ),
    )
    .await
    .map_err(|_| "vad-sample-timeout".to_string())?
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn accepts_the_web_and_lan_sources_the_initial_sync_reads() {
        for url in [
            "https://cdn.example.com/a.mkv",
            "http://192.168.1.10:8096/videos/x.mkv",
            "http://10.0.0.5/x.mkv",
            "http://nas.local:32400/library/parts/1/file.mkv",
            "http://127.0.0.1:11470/abc/0",
            "http://localhost:11470/abc/0",
            "HTTP://[::1]:11470/abc/0",
        ] {
            assert_eq!(drift_source(url), Ok(()), "{url}");
        }
    }

    #[test]
    fn refuses_file_paths_and_other_schemes() {
        for url in [
            "/Users/me/movie.mkv",
            "C:\\movie.mkv",
            "file:///Users/me/movie.mkv",
            "ftp://host/x.mkv",
            "gopher://host/1",
            "concat:a.mkv|b.mkv",
            "http://",
            "https:///x.mkv",
            "",
        ] {
            assert!(drift_source(url).is_err(), "{url}");
        }
    }

    #[test]
    fn only_one_sample_runs_at_a_time() {
        let slot = AtomicBool::new(false);
        let first = SampleSlot::acquire(&slot).expect("free slot");
        assert!(SampleSlot::acquire(&slot).is_none());
        drop(first);
        assert!(SampleSlot::acquire(&slot).is_some());
    }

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
