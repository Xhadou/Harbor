use std::sync::{Mutex, OnceLock};
use tauri::{AppHandle, Emitter, Manager};
use windows::core::HSTRING;
use windows::Foundation::{TimeSpan, TypedEventHandler, Uri};
use windows::Media::{
    MediaPlaybackStatus, MediaPlaybackType, PlaybackPositionChangeRequestedEventArgs,
    SystemMediaTransportControls, SystemMediaTransportControlsButton,
    SystemMediaTransportControlsButtonPressedEventArgs,
    SystemMediaTransportControlsTimelineProperties,
};
use windows::Storage::Streams::RandomAccessStreamReference;
use windows::Win32::Foundation::HWND;
use windows::Win32::System::WinRT::ISystemMediaTransportControlsInterop;

/// Windows counts time in steps of 100 ns.
const TICKS_PER_SECOND: f64 = 10_000_000.0;

struct Holder(SystemMediaTransportControls);
unsafe impl Send for Holder {}
unsafe impl Sync for Holder {}

static SMTC: OnceLock<Option<Holder>> = OnceLock::new();

#[derive(PartialEq)]
struct Published {
    playing: bool,
    title: String,
    subtitle: String,
    art_url: Option<String>,
    duration_ticks: i64,
    position_ticks: i64,
}

static LAST_PUSHED: OnceLock<Mutex<Option<Published>>> = OnceLock::new();

fn controls() -> Option<&'static SystemMediaTransportControls> {
    SMTC.get().and_then(|h| h.as_ref()).map(|h| &h.0)
}

pub fn init(app: &AppHandle) {
    let created = SMTC.get_or_init(|| match build(app) {
        Ok(smtc) => Some(Holder(smtc)),
        Err(e) => {
            eprintln!("[harbor::media] SMTC init failed: {e:?}");
            None
        }
    });
    if created.is_some() {
        eprintln!("[harbor::media] SMTC session registered");
    }
}

fn build(app: &AppHandle) -> windows::core::Result<SystemMediaTransportControls> {
    let window = app
        .get_webview_window("main")
        .ok_or_else(windows::core::Error::empty)?;
    let raw = window.hwnd().map_err(|_| windows::core::Error::empty())?;
    let hwnd = HWND(raw.0 as *mut _);
    let interop = windows::core::factory::<
        SystemMediaTransportControls,
        ISystemMediaTransportControlsInterop,
    >()?;
    let smtc: SystemMediaTransportControls = unsafe { interop.GetForWindow(hwnd)? };
    smtc.SetIsPlayEnabled(true)?;
    smtc.SetIsPauseEnabled(true)?;
    smtc.SetIsNextEnabled(true)?;
    smtc.SetIsPreviousEnabled(true)?;
    smtc.SetIsStopEnabled(true)?;
    smtc.SetIsEnabled(false)?;
    let handle = app.clone();
    smtc.ButtonPressed(
        &TypedEventHandler::new(
            move |_,
                  args: windows::core::Ref<
                '_,
                SystemMediaTransportControlsButtonPressedEventArgs,
            >| {
                if let Some(a) = args.as_ref() {
                    let name = match a.Button()? {
                        SystemMediaTransportControlsButton::Play => "play",
                        SystemMediaTransportControlsButton::Pause => "pause",
                        SystemMediaTransportControlsButton::Next => "next",
                        SystemMediaTransportControlsButton::Previous => "previous",
                        SystemMediaTransportControlsButton::Stop => "stop",
                        _ => return Ok(()),
                    };
                    // A paused film behind another window ignores the media keys. A click in
                    // Windows' panel is meant for it, though the panel covers Harbor's focus.
                    let clicked = crate::media_panel_win::is_clicked();
                    let from = if clicked { "panel:" } else { "" };
                    let _ = handle.emit("harbor://media-key", format!("{from}{name}"));
                }
                Ok(())
            },
        ),
    )?;
    let handle = app.clone();
    smtc.PlaybackPositionChangeRequested(&TypedEventHandler::new(
        move |_, args: windows::core::Ref<'_, PlaybackPositionChangeRequestedEventArgs>| {
            if let Some(args) = args.as_ref() {
                let seconds = args.RequestedPlaybackPosition()?.Duration as f64 / TICKS_PER_SECOND;
                let _ = handle.emit("harbor://media-seek-absolute", seconds);
            }
            Ok(())
        },
    ))?;
    Ok(smtc)
}

fn sanitize(s: &str) -> String {
    s.trim()
        .chars()
        .map(|c| if c.is_control() { ' ' } else { c })
        .take(256)
        .collect()
}

fn ticks(seconds: Option<f64>) -> i64 {
    seconds
        .filter(|value| value.is_finite() && *value >= 0.0)
        .map(|value| (value * TICKS_PER_SECOND).min(i64::MAX as f64) as i64)
        .unwrap_or(0)
}

fn update_timeline(
    smtc: &SystemMediaTransportControls,
    duration_ticks: i64,
    position_ticks: i64,
) -> windows::core::Result<()> {
    let duration = duration_ticks.max(0);
    let position = position_ticks.max(0);
    let timeline = SystemMediaTransportControlsTimelineProperties::new()?;
    timeline.SetStartTime(TimeSpan { Duration: 0 })?;
    timeline.SetMinSeekTime(TimeSpan { Duration: 0 })?;
    timeline.SetEndTime(TimeSpan { Duration: duration })?;
    timeline.SetMaxSeekTime(TimeSpan { Duration: duration })?;
    timeline.SetPosition(TimeSpan {
        Duration: if duration > 0 {
            position.min(duration)
        } else {
            0
        },
    })?;
    smtc.UpdateTimelineProperties(&timeline)
}

pub fn update(
    playing: bool,
    title: &str,
    subtitle: &str,
    art_url: Option<&str>,
    duration_sec: Option<f64>,
    position_sec: Option<f64>,
) {
    let Some(smtc) = controls() else { return };
    let next = Published {
        playing,
        title: sanitize(title),
        subtitle: sanitize(subtitle),
        art_url: art_url
            .filter(|url| url.starts_with("https://") && url.len() <= 2048)
            .map(str::to_owned),
        duration_ticks: ticks(duration_sec),
        position_ticks: ticks(position_sec),
    };

    let last = LAST_PUSHED.get_or_init(|| Mutex::new(None));
    let mut guard = last.lock().unwrap_or_else(|error| error.into_inner());
    let metadata_changed = guard.as_ref().is_none_or(|old| {
        old.title != next.title || old.subtitle != next.subtitle || old.art_url != next.art_url
    });
    let status_changed = guard.as_ref().is_none_or(|old| old.playing != next.playing);
    let timeline_changed = metadata_changed
        || guard.as_ref().is_none_or(|old| {
            old.duration_ticks != next.duration_ticks || old.position_ticks != next.position_ticks
        });
    if !metadata_changed && !status_changed && !timeline_changed {
        return;
    }

    let result = (|| -> windows::core::Result<()> {
        // Enable only when a session is first published (or after clear).
        // Re-enabling on every timeline refresh can unnecessarily signal
        // activity while another application's session is current.
        if guard.is_none() {
            smtc.SetIsEnabled(true)?;
        }
        if status_changed {
            smtc.SetPlaybackStatus(if playing {
                MediaPlaybackStatus::Playing
            } else {
                MediaPlaybackStatus::Paused
            })?;
        }
        if metadata_changed {
            let du = smtc.DisplayUpdater()?;
            // Clear the previous title and picture first.
            du.ClearAll()?;
            du.SetType(MediaPlaybackType::Video)?;
            let video = du.VideoProperties()?;
            video.SetTitle(&HSTRING::from(next.title.as_str()))?;
            video.SetSubtitle(&HSTRING::from(next.subtitle.as_str()))?;
            if let Some(url) = next.art_url.as_deref() {
                if let Ok(uri) = Uri::CreateUri(&HSTRING::from(url)) {
                    if let Ok(stream) = RandomAccessStreamReference::CreateFromUri(&uri) {
                        let _ = du.SetThumbnail(&stream);
                    }
                }
            }
            du.Update()?;
        }
        if timeline_changed {
            update_timeline(smtc, next.duration_ticks, next.position_ticks)?;
        }
        Ok(())
    })();
    if let Err(error) = &result {
        eprintln!("[harbor::media] SMTC update failed: {error}");
    }
    // Failed pushes remain retryable.
    *guard = result.ok().map(|_| next);
}

pub fn seeked(position_sec: f64) {
    let Some(smtc) = controls() else { return };
    let last = LAST_PUSHED.get_or_init(|| Mutex::new(None));
    let mut guard = last.lock().unwrap_or_else(|error| error.into_inner());
    let Some(state) = guard.as_mut() else { return };
    let position = ticks(Some(position_sec));
    if update_timeline(smtc, state.duration_ticks, position).is_ok() {
        state.position_ticks = position;
    }
}

pub fn clear() {
    let Some(smtc) = controls() else { return };
    let last = LAST_PUSHED.get_or_init(|| Mutex::new(None));
    let mut guard = last.lock().unwrap_or_else(|error| error.into_inner());
    // Refocusing or replaying the same title must enable the session again.
    *guard = None;
    let _ = smtc.SetPlaybackStatus(MediaPlaybackStatus::Closed);
    if let Ok(du) = smtc.DisplayUpdater() {
        let _ = du.ClearAll();
        let _ = du.Update();
    }
    let _ = update_timeline(smtc, 0, 0);
    let _ = smtc.SetIsEnabled(false);
}
