//! How a film begins: when mpv said what and when its window came up, counted from the moment
//! the film was asked for. In 1 of 58 first films on a machine the picture came 3.5 s late, by
//! itself and for a reason not found; the next one then says which part took the time.

use std::collections::BTreeMap;
use std::path::PathBuf;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use serde::Serialize;
use tauri::{AppHandle, Listener, Manager, WebviewWindow};
use windows::Win32::UI::WindowsAndMessaging::{GetClientRect, IsWindowVisible};

const PROBE: Duration = Duration::from_millis(40);
const LIMIT: Duration = Duration::from_secs(30);
const AFTER: Duration = Duration::from_secs(4);

/// The first time of each thing, in milliseconds.
pub(super) type Times = BTreeMap<String, u128>;

#[derive(Default, Serialize)]
struct Told {
    first: Times,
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

    pub(super) fn first(&self, name: &str) -> Option<u128> {
        self.clock.first(name)
    }

    pub(super) fn times(&self) -> Times {
        let told = self.clock.told.lock().unwrap_or_else(|e| e.into_inner());
        told.first.clone()
    }
}

/// Watches from now on, and in the end writes `begin.json` with every line of it.
pub(super) fn watch(app: &AppHandle, window: &WebviewWindow, out: PathBuf) -> Watch {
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
        let (mut read, mut size) = (0, None);
        loop {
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
            let shown = told.first("moving");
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
