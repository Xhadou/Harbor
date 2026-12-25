//! The page's own player while a film is slow to begin: its loading screen has to stay until
//! there is a picture, so that nobody looks at black. Needs a demo build (src/lib/demo), which
//! is signed in without an account. Opening a film's file leads straight into the player.

use std::time::{Duration, Instant};

use serde::Serialize;
use tauri::{AppHandle, Emitter, PhysicalPosition, PhysicalSize, WebviewWindow};

use super::hands::{Check, Hands};
use super::run::{photo, save};
use super::{begin, pixels, Request};

const PROBE: Duration = Duration::from_millis(120);
const START: Duration = Duration::from_secs(90);
const LIMIT: Duration = Duration::from_secs(40);
/// How long to go on once the film runs.
const AFTER: u128 = 3000;

/// Leaves out the walk through the pages, which would go on while the film plays.
const STAY: &str = r#"sessionStorage.setItem("harbor.demo.at", "99"); location.reload();"#;
const HOME: &str = r#"[...document.querySelectorAll("h1, h2, h3, span")]
  .some((e) => e.textContent.trim() === "Continue Watching")"#;

/// The demo build refuses the native player. Here it gets it, for one film of our own, but never
/// hears which tracks to take: it waits 2 s for that before the first frame.
const HOLD_BACK: &str = r#"(() => {
  const demo = window.__harborDemo;
  if (!demo) return "not a demo build";
  const before = demo.invoke;
  window.__smokeRefused = [];
  demo.invoke = async (cmd, args, options) => {
    if (cmd === "mpv_select_preloaded_tracks") return false;
    if (cmd.startsWith("mpv_")) return window.__TAURI_INTERNALS__.invoke(cmd, args, options);
    try {
      return await before(cmd, args, options);
    } catch (error) {
      window.__smokeRefused.push(cmd);
      throw error;
    }
  };
  return "ready";
})()"#;
const LOADER: &str = r#"(() => {
  const loader = document.querySelector(".harbor-connecting");
  return loader && Number(getComputedStyle(loader).opacity);
})()"#;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Seen {
    ms: u128,
    /// How opaque the loading screen is; none while there is none.
    loader: Option<f64>,
    mean: f64,
    spread: f64,
    green_edges: usize,
}

impl Seen {
    fn black(&self) -> bool {
        self.mean < 2.0 && self.spread < 1.0
    }
}

pub(super) async fn run(
    app: &AppHandle,
    window: &WebviewWindow,
    request: &Request,
    checks: &mut Vec<Check>,
) -> Result<(), String> {
    let text = |e: tauri::Error| e.to_string();
    let hands = Hands { window };
    window
        .set_position(PhysicalPosition { x: 0, y: 0 })
        .map_err(text)?;
    // The clip's own shape, so that its green frame is at the window's edges.
    window
        .set_size(PhysicalSize {
            width: 1344,
            height: 756,
        })
        .map_err(text)?;
    window.eval(STAY).map_err(text)?;
    let asked = Instant::now();
    loop {
        tokio::time::sleep(Duration::from_secs(2)).await;
        // While the page loads anew it answers nothing.
        if hands.asks(HOME).await.is_ok_and(|answer| answer == "true") {
            break;
        }
        if asked.elapsed() > START {
            return Err("the demo's home page did not come".to_string());
        }
    }
    let ready = hands.asks(HOLD_BACK).await?;
    if ready != "\"ready\"" {
        return Err(ready);
    }
    window.set_always_on_top(true).map_err(text)?;
    crate::windows_shell::force_show_foreground(window);
    hands.step_aside()?;
    tokio::time::sleep(Duration::from_secs(2)).await;

    let watch = begin::watch(app, window, request.out.clone());
    let from = Instant::now();
    app.emit("harbor:open-file", request.clip.to_string_lossy())
        .map_err(text)?;
    let mut seen: Vec<Seen> = Vec::new();
    let mut kept = false;
    let last = loop {
        let loader = hands.asks(LOADER).await?;
        let picture = photo(window)?;
        let found = pixels::study(&picture, &picture, 1.0);
        let now = Seen {
            ms: from.elapsed().as_millis(),
            loader: loader.parse().ok(),
            mean: found.frame_mean,
            spread: found.frame_spread,
            green_edges: found.green_edges,
        };
        let over = watch
            .first("playback-restart")
            .is_some_and(|at| now.ms > at + AFTER);
        if !kept && now.loader.is_some() && seen.iter().filter(|s| s.loader.is_some()).count() > 5 {
            save(&picture, &request.out.join("loader.png"))?;
            kept = true;
        }
        if now.black() {
            save(&picture, &request.out.join(format!("black-{}.png", now.ms)))?;
        }
        seen.push(now);
        if over || from.elapsed() > LIMIT {
            break picture;
        }
        tokio::time::sleep(PROBE).await;
    };
    save(&last, &request.out.join("film.png"))?;
    let refused = hands.asks("window.__smokeRefused").await?;
    eprintln!("[harbor::smoke] the demo refused {refused}");
    let json = serde_json::to_vec_pretty(&seen).map_err(|e| e.to_string())?;
    std::fs::write(request.out.join("loader.json"), json).map_err(|e| e.to_string())?;

    let first = watch.first("playback-restart");
    let opened = seen.iter().find(|s| s.loader.is_some()).map(|s| s.ms);
    let waiting: Vec<&Seen> = seen
        .iter()
        .filter(|s| opened.is_some_and(|at| s.ms >= at) && first.is_some_and(|at| s.ms < at))
        .collect();
    let covered = waiting.iter().all(|s| s.loader.is_some_and(|o| o > 0.99));
    let waited = first.unwrap_or(0).saturating_sub(opened.unwrap_or(0));
    checks.push(Check::new(
        "loader-while-waiting",
        covered && waiting.len() > 4 && waited > 1500,
        format!(
            "opened at {opened:?}, first frame at {first:?}, {} looks, all covered {covered}",
            waiting.len()
        ),
    ));
    let black: Vec<u128> = seen.iter().filter(|s| s.black()).map(|s| s.ms).collect();
    checks.push(Check::new(
        "never-black",
        opened.is_some() && black.is_empty(),
        format!("{} looks, black at {black:?}", seen.len()),
    ));
    let end = seen.last().ok_or("nothing seen")?;
    checks.push(Check::new(
        "film-after-loader",
        end.loader.is_none() && end.mean > 20.0 && end.spread > 10.0 && end.green_edges >= 2,
        format!(
            "loader {:?}, mean {:.0}, spread {:.0}, {} green edges",
            end.loader, end.mean, end.spread, end.green_edges
        ),
    ));
    watch.done.await.map_err(text)
}
