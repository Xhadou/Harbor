//! How a film begins: when mpv said what, when its window came up and when the first picture
//! was on the screen, all counted from the moment the film was asked for.

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use serde::Serialize;
use tauri::{AppHandle, Listener, Manager, WebviewWindow};
use windows::Win32::UI::WindowsAndMessaging::{GetClientRect, IsWindowVisible};

use super::run::photo;
use super::{hands, pixels};

const PROBE: Duration = Duration::from_millis(40);
/// One photograph in this many probes: each costs the machine more than all the rest.
const PHOTO_EVERY: u32 = 6;
const LIMIT: Duration = Duration::from_secs(30);
/// How long to go on after the first picture, in case it goes away again.
const AFTER: Duration = Duration::from_secs(4);

#[derive(Default, Serialize)]
struct Told {
    /// The first time of each thing, in milliseconds.
    first: BTreeMap<String, u128>,
    lines: Vec<String>,
}

struct Clock {
    from: Instant,
    told: Mutex<Told>,
}

impl Clock {
    fn note(&self, name: Option<&str>, line: &str) {
        let now = self.from.elapsed().as_millis();
        let mut told = self.told.lock().unwrap_or_else(|e| e.into_inner());
        if let Some(name) = name {
            if told.first.contains_key(name) {
                return;
            }
            told.first.insert(name.to_string(), now);
        }
        told.lines.push(format!("{now:>6} {line}"));
    }

    fn first(&self, name: &str) -> Option<u128> {
        let told = self.told.lock().unwrap_or_else(|e| e.into_inner());
        told.first.get(name).copied()
    }

    /// What the page is told, each kind once. mpv's clock counts when it leaves its start.
    fn hear(&self, payload: &str) {
        let Ok(event) = serde_json::from_str::<serde_json::Value>(payload) else {
            return;
        };
        let word = |key: &str| event[key].as_str().unwrap_or_default().to_string();
        match word("event").as_str() {
            "property-change" if word("name") == "time-pos" => {
                if event["data"].as_f64().is_some_and(|at| at > 0.0) {
                    self.note(Some("moving"), "the clock moves");
                }
            }
            "property-change" | "log" => {}
            name => self.note(Some(name), &format!("event {name}")),
        }
    }
}

pub(super) struct Watch {
    clock: Arc<Clock>,
    pub done: tauri::async_runtime::JoinHandle<()>,
}

impl Watch {
    pub(super) fn note(&self, name: &str) {
        self.clock.note(Some(name), name);
    }
}

/// Watches from now on and writes `begin.json`. Only with `photos` does it look at the screen,
/// so that the other runs are not slowed down by it.
pub(super) fn watch(app: &AppHandle, window: &WebviewWindow, out: PathBuf, photos: bool) -> Watch {
    let clock = Arc::new(Clock {
        from: Instant::now(),
        told: Mutex::default(),
    });
    let log = app
        .path()
        .app_data_dir()
        .map(|dir| dir.join("harbor-mpv.log"));
    // The film before this one wrote into it as well.
    if let Ok(log) = &log {
        let _ = std::fs::remove_file(log);
    }
    let heard = clock.clone();
    let ear = app.listen_any("mpv://event", move |event| heard.hear(event.payload()));
    let (app, window, told) = (app.clone(), window.clone(), clock.clone());
    let done = tauri::async_runtime::spawn(async move {
        let (mut read, mut size, mut lit) = (0, None, false);
        for probe in 0.. {
            if let Some(text) = log.as_ref().ok().and_then(|log| std::fs::read(log).ok()) {
                let text = String::from_utf8_lossy(&text);
                let lines: Vec<&str> = text.lines().filter(|line| !line.is_empty()).collect();
                for line in lines.iter().skip(read) {
                    told.note(None, line);
                }
                read = read.max(lines.len());
            }
            let now = video_size(&window);
            if now != size {
                told.note(None, &format!("video window {now:?}"));
                if now.is_some_and(|(_, _, visible)| visible) {
                    told.note(Some("window"), "video window shown");
                }
                size = now;
            }
            if photos && probe % PHOTO_EVERY == 0 && hands::uncovered(&window).unwrap_or(false) {
                let bright = photo(&window)
                    .map(|seen| pixels::study(&seen, &seen, 1.0).frame_mean > 20.0)
                    .unwrap_or(false);
                if bright != lit {
                    let what = if bright { "a picture" } else { "no picture" };
                    told.note(None, what);
                }
                if bright {
                    told.note(Some("picture"), "the first picture");
                }
                lit = bright;
            }
            let shown = told.first(if photos { "picture" } else { "moving" });
            let over =
                shown.is_some_and(|at| told.from.elapsed().as_millis() > at + AFTER.as_millis());
            if over || told.from.elapsed() > LIMIT {
                break;
            }
            tokio::time::sleep(PROBE).await;
        }
        app.unlisten(ear);
        let told = told.told.lock().unwrap_or_else(|e| e.into_inner());
        let saved = serde_json::to_vec_pretty(&*told)
            .map_err(|e| e.to_string())
            .and_then(|json| {
                std::fs::write(out.join("begin.json"), json).map_err(|e| e.to_string())
            });
        if let Err(error) = saved {
            eprintln!("[harbor::smoke] begin.json not written: {error}");
        }
    });
    Watch { clock, done }
}

fn video_size(window: &WebviewWindow) -> Option<(i32, i32, bool)> {
    let video = *crate::mpv_window_win::video_children(window.hwnd().ok()?).first()?;
    let mut inside = Default::default();
    unsafe { GetClientRect(video, &mut inside) }.ok()?;
    let visible = unsafe { IsWindowVisible(video) }.as_bool();
    Some((inside.right, inside.bottom, visible))
}
