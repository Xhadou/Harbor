//! The second run: where the window goes for full screen and for both styles of picture in
//! picture, whether the film plays on through it, and whether the PC stays awake for it.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::time::Duration;

use tauri::{AppHandle, Manager, WebviewWindow};
use windows::Win32::Foundation::{HWND, LPARAM, POINT, WPARAM};
use windows::Win32::Graphics::Gdi::ClientToScreen;
use windows::Win32::UI::WindowsAndMessaging::{
    GetWindowLongW, IsWindowVisible, PostMessageW, GWL_EXSTYLE, WM_CLOSE, WS_EX_TOPMOST,
};

use super::hands::Check;
use super::requests::listed;
use super::run::{photo, play, save};
use super::Request;
use crate::fullscreen::FullscreenState;
use crate::mpv::MpvState;
use crate::mpv_window_win::video_children;
use crate::pip::PipState;
use crate::pip_window::{PipWindowState, PIP_LABEL};
use crate::window_rect::{video_shape, Rect};
use crate::windows_shell::frame::{border, bounds, screen_of};

const SETTLE: Duration = Duration::from_millis(1500);
const PROBE: Duration = Duration::from_millis(100);
/// mpv's clock may tremble by less than a frame of the clip.
const TREMBLE: f64 = 0.05;

type Outcome<T> = Result<T, String>;

fn text(error: impl std::fmt::Display) -> String {
    error.to_string()
}

pub(super) async fn run(
    app: &AppHandle,
    window: &WebviewWindow,
    request: &Request,
    checks: &mut Vec<Check>,
) -> Outcome<()> {
    awake(checks, "asleep-before", false).await?;
    play(app, window, request).await?;
    awake(checks, "awake-while-playing", true).await?;
    pause(app, true).await?;
    awake(checks, "asleep-while-paused", false).await?;
    pause(app, false).await?;

    let main = Handle::of(window)?;
    full_screen(app, main, "full-screen", checks).await?;
    let normal = main.bounds()?;
    window.maximize().map_err(text)?;
    tokio::time::sleep(SETTLE).await;
    full_screen(app, main, "full-screen-from-maximised", checks).await?;
    let kept = window.is_maximized().map_err(text)?;
    window.unmaximize().map_err(text)?;
    tokio::time::sleep(SETTLE).await;
    let after = main.bounds()?;
    checks.push(Check::new(
        "maximised-again",
        kept && after == normal,
        format!("maximised {kept}, then {after:?}, was {normal:?}"),
    ));

    let clock = Clock::watch(app);
    resized(app, main, checks).await?;
    checks.push(clock.stop("resized-plays-on").await);
    let clock = Clock::watch(app);
    detached(app, main, request, checks).await?;
    checks.push(clock.stop("detached-plays-on").await);
    closed(app, checks).await
}

/// A window's handle that may be kept while waiting; the window outlives the run.
#[derive(Clone, Copy)]
struct Handle(isize);

impl Handle {
    fn of(window: &WebviewWindow) -> Outcome<Self> {
        window
            .hwnd()
            .map(|hwnd| Self(hwnd.0 as isize))
            .map_err(text)
    }

    fn hwnd(self) -> HWND {
        HWND(self.0 as *mut _)
    }

    fn bounds(self) -> Outcome<Rect> {
        bounds(self.hwnd()).ok_or_else(|| "window without a place".to_string())
    }

    /// The window's inside, on the screen.
    fn inside(self) -> Outcome<Rect> {
        let outer = self.bounds()?;
        let (wider, taller) = border(self.hwnd());
        let mut corner = POINT::default();
        if !unsafe { ClientToScreen(self.hwnd(), &mut corner) }.as_bool() {
            return Err("window without an inside".to_string());
        }
        Ok(Rect {
            x: corner.x,
            y: corner.y,
            w: outer.w - wider,
            h: outer.h - taller,
        })
    }

    fn videos(self) -> Vec<isize> {
        let children = video_children(self.hwnd());
        children.iter().map(|child| child.0 as isize).collect()
    }

    fn on_top(self) -> bool {
        let style = unsafe { GetWindowLongW(self.hwnd(), GWL_EXSTYLE) } as u32;
        style & WS_EX_TOPMOST.0 != 0
    }

    /// Whether this is a small window as it should be: above the others, clear of the taskbar
    /// and in the video's shape.
    fn is_small(self, shape: f64) -> Outcome<(bool, String)> {
        let place = self.bounds()?;
        let inside = self.inside()?;
        let work = screen_of(self.hwnd()).ok_or("no screen")?.work;
        let clear = place.x >= work.x
            && place.y >= work.y
            && place.right() <= work.right()
            && place.bottom() <= work.bottom();
        let ratio = f64::from(inside.w) / f64::from(inside.h);
        let fits = (ratio / shape - 1.0).abs() <= 0.01;
        let top = self.on_top();
        Ok((
            clear && fits && top,
            format!("{inside:?}, ratio {ratio:.3} of {shape:.3}, on top {top}, in {work:?}"),
        ))
    }
}

async fn number(app: &AppHandle, name: &str) -> Option<f64> {
    crate::mpv::mpv_get_property(app.state::<MpvState>(), name.to_string())
        .await
        .ok()?
        .as_f64()
}

async fn pause(app: &AppHandle, on: bool) -> Outcome<()> {
    crate::mpv::mpv_set_property(app.state::<MpvState>(), "pause".into(), on.into())
        .await
        .map(|_| ())
        .map_err(text)
}

async fn awake(checks: &mut Vec<Check>, name: &'static str, wanted: bool) -> Outcome<()> {
    tokio::time::sleep(SETTLE).await;
    let output = tokio::process::Command::new("powercfg")
        .arg("/requests")
        .output()
        .await
        .map_err(|e| format!("powercfg: {e}"))?;
    let list = String::from_utf8_lossy(&output.stdout);
    let program = std::env::current_exe().map_err(text)?;
    let program = program.file_name().and_then(|name| name.to_str());
    let program = program.ok_or("program without a name")?;
    let seen = ["DISPLAY:", "SYSTEM:"].map(|heading| listed(&list, heading, program));
    checks.push(Check::new(
        name,
        seen == [Some(wanted); 2],
        format!("display and system: {seen:?}"),
    ));
    Ok(())
}

/// In and out again. The window has to cover its screen and then be exactly where it was.
async fn full_screen(
    app: &AppHandle,
    main: Handle,
    name: &'static str,
    checks: &mut Vec<Check>,
) -> Outcome<()> {
    let before = main.bounds()?;
    let screen = screen_of(main.hwnd()).ok_or("no screen")?.whole;
    let state = || app.state::<FullscreenState>();
    crate::fullscreen::window_fullscreen_enter(app.clone(), state()).await?;
    tokio::time::sleep(SETTLE).await;
    let covered = main.bounds()?;
    crate::fullscreen::window_fullscreen_exit(app.clone(), state(), None).await?;
    tokio::time::sleep(SETTLE).await;
    let after = main.bounds()?;
    checks.push(Check::new(
        name,
        covered == screen && after == before,
        format!("{covered:?} on {screen:?}, then {after:?}, was {before:?}"),
    ));
    Ok(())
}

async fn shape(app: &AppHandle) -> f64 {
    let whole = |value: Option<f64>| value.map(|value| value as i64);
    video_shape(
        whole(number(app, "dwidth").await),
        whole(number(app, "dheight").await),
        None,
    )
}

/// The "Resize" style: Harbor's own window made small.
async fn resized(app: &AppHandle, main: Handle, checks: &mut Vec<Check>) -> Outcome<()> {
    let (before, videos) = (main.bounds()?, main.videos());
    let state = || app.state::<PipState>();
    crate::pip::window_pip_enter(app.clone(), state()).await?;
    tokio::time::sleep(SETTLE).await;
    let (small, detail) = main.is_small(shape(app).await)?;
    let same = !videos.is_empty() && main.videos() == videos;
    checks.push(Check::new(
        "resized",
        small && same,
        format!("{detail}, same video {same}"),
    ));
    crate::pip::window_pip_exit(app.clone(), state()).await?;
    tokio::time::sleep(SETTLE).await;
    let (after, same) = (main.bounds()?, main.videos() == videos);
    checks.push(Check::new(
        "resized-back",
        after == before && same && !main.on_top(),
        format!(
            "{after:?}, was {before:?}, same video {same}, on top {}",
            main.on_top()
        ),
    ));
    Ok(())
}

/// The "Detached" style: a window of its own that the video moves to.
async fn detached(
    app: &AppHandle,
    main: Handle,
    request: &Request,
    checks: &mut Vec<Check>,
) -> Outcome<()> {
    let videos = main.videos();
    let state = || app.state::<PipWindowState>();
    crate::pip_window::pip_window_enter(app.clone(), state()).await?;
    tokio::time::sleep(SETTLE).await;
    let window = app
        .get_webview_window(PIP_LABEL)
        .ok_or("small window missing")?;
    let pip = Handle::of(&window)?;
    let (small, detail) = pip.is_small(shape(app).await)?;
    let moved = !videos.is_empty() && pip.videos() == videos && main.videos().is_empty();
    let inside = pip.inside()?;
    let fills = videos
        .iter()
        .all(|video| Handle(*video).bounds().is_ok_and(|place| place == inside));
    save(&photo(&window)?, &request.out.join("detached.png"))?;
    checks.push(Check::new(
        "detached",
        small && moved && fills,
        format!("{detail}, video moved {moved}, fills it {fills}"),
    ));

    crate::pip_window::pip_window_exit(app.clone(), state()).await?;
    tokio::time::sleep(SETTLE).await;
    let back = main.videos() == videos && pip.videos().is_empty();
    let hidden = !unsafe { IsWindowVisible(pip.hwnd()) }.as_bool();
    checks.push(Check::new(
        "detached-back",
        back && hidden,
        format!("video back {back}, small window hidden {hidden}"),
    ));
    Ok(())
}

/// Alt+F4 on the detached window, which would take mpv's window down with it. As its Close
/// button does, this puts the video back and stops the film; mpv has to be there still.
async fn closed(app: &AppHandle, checks: &mut Vec<Check>) -> Outcome<()> {
    let state = || app.state::<PipWindowState>();
    crate::pip_window::pip_window_enter(app.clone(), state()).await?;
    tokio::time::sleep(SETTLE).await;
    let window = app
        .get_webview_window(PIP_LABEL)
        .ok_or("small window missing")?;
    let pip = Handle::of(&window)?;
    unsafe { PostMessageW(Some(pip.hwnd()), WM_CLOSE, WPARAM(0), LPARAM(0)) }.map_err(text)?;
    tokio::time::sleep(SETTLE * 2).await;
    let left = pip.videos().len();
    let active = state().active.load(Ordering::SeqCst);
    let idle = crate::mpv::mpv_get_property(app.state::<MpvState>(), "idle-active".into()).await;
    let alive = matches!(&idle, Ok(value) if value.as_str() == Some("yes"));
    checks.push(Check::new(
        "detached-closed",
        left == 0 && !active && alive,
        format!("videos left behind {left}, still active {active}, mpv idle: {idle:?}"),
    ));
    Ok(())
}

/// Reads mpv's clock all the while something is done to the window.
struct Clock {
    stop: Arc<AtomicBool>,
    task: tauri::async_runtime::JoinHandle<Vec<f64>>,
}

impl Clock {
    fn watch(app: &AppHandle) -> Self {
        let stop = Arc::new(AtomicBool::new(false));
        let (app, stopped) = (app.clone(), stop.clone());
        let task = tauri::async_runtime::spawn(async move {
            let mut seen = Vec::new();
            while !stopped.load(Ordering::SeqCst) {
                seen.extend(number(&app, "time-pos").await);
                tokio::time::sleep(PROBE).await;
            }
            seen
        });
        Self { stop, task }
    }

    async fn stop(self, name: &'static str) -> Check {
        self.stop.store(true, Ordering::SeqCst);
        let seen = self.task.await.unwrap_or_default();
        let back = seen
            .windows(2)
            .map(|pair| pair[0] - pair[1])
            .fold(0.0, f64::max);
        let (first, last) = (seen.first().copied(), seen.last().copied());
        let on = matches!((first, last), (Some(first), Some(last)) if last > first + 1.0);
        Check::new(
            name,
            on && back <= TREMBLE,
            format!(
                "{first:?} to {last:?} in {} readings, back by {back:.3} at most",
                seen.len()
            ),
        )
    }
}
