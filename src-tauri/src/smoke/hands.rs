//! Uses the window the way a person does, with the real pointer on the real screen: its
//! buttons, its top strip and its edges are all drawn by the page.

use std::time::Duration;

use serde::Serialize;
use tauri::{AppHandle, PhysicalPosition, WebviewWindow};
use windows::Win32::Foundation::{HWND, POINT};
use windows::Win32::Graphics::Gdi::ClientToScreen;
use windows::Win32::UI::Input::KeyboardAndMouse::{
    SendInput, INPUT, INPUT_0, INPUT_MOUSE, MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_LEFTUP,
    MOUSEEVENTF_WHEEL, MOUSEINPUT, MOUSE_EVENT_FLAGS,
};
use windows::Win32::UI::WindowsAndMessaging::{
    GetAncestor, SetCursorPos, WindowFromPoint, GA_ROOT,
};

use super::pixels::Photo;

/// The page hears of a press, tells the native side, and Windows animates the result.
const ANSWER: Duration = Duration::from_millis(1200);
const SHORT: Duration = Duration::from_millis(60);
/// The window's buttons, from the right: 46 by 32 CSS pixels each (shell.css).
const BUTTON_WIDTH: f64 = 46.0;
const BUTTON_MIDDLE: f64 = 16.0;

#[derive(Serialize)]
pub(super) struct Check {
    name: &'static str,
    ok: bool,
    detail: String,
}

#[derive(Clone, Copy)]
pub(super) enum Button {
    Close,
    Maximise,
    Minimise,
}

impl Check {
    pub(super) fn new(name: &'static str, ok: bool, detail: String) -> Self {
        Self { name, ok, detail }
    }
}

type Outcome<T> = Result<T, String>;

fn text(error: impl std::fmt::Display) -> String {
    error.to_string()
}

/// Whether no other window lies over any part of this one.
pub(super) fn uncovered(window: &WebviewWindow) -> Outcome<bool> {
    let hwnd = window.hwnd().map_err(text)?;
    let size = window.inner_size().map_err(text)?;
    for (across, down) in (1..=9).flat_map(|x| (1..=9).map(move |y| (x, y))) {
        let point = on_screen(
            hwnd,
            size.width as i32 * across / 10,
            size.height as i32 * down / 10,
        )?;
        if unsafe { GetAncestor(WindowFromPoint(point), GA_ROOT) } != hwnd {
            return Ok(false);
        }
    }
    Ok(true)
}

fn on_screen(hwnd: HWND, x: i32, y: i32) -> Outcome<POINT> {
    let mut point = POINT { x, y };
    if !unsafe { ClientToScreen(hwnd, &mut point) }.as_bool() {
        return Err("window position unknown".to_string());
    }
    Ok(point)
}

pub(super) struct Hands<'a> {
    pub window: &'a WebviewWindow,
}

impl Hands<'_> {
    /// Moves to a place inside the window, in its own pixels.
    fn point(&self, x: i32, y: i32) -> Outcome<()> {
        let point = on_screen(self.window.hwnd().map_err(text)?, x, y)?;
        unsafe { SetCursorPos(point.x, point.y) }.map_err(text)
    }

    fn mouse(&self, flags: MOUSE_EVENT_FLAGS) -> Outcome<()> {
        self.send(flags, 0)
    }

    fn send(&self, flags: MOUSE_EVENT_FLAGS, data: i32) -> Outcome<()> {
        let input = INPUT {
            r#type: INPUT_MOUSE,
            Anonymous: INPUT_0 {
                mi: MOUSEINPUT {
                    dwFlags: flags,
                    mouseData: data as u32,
                    ..Default::default()
                },
            },
        };
        match unsafe { SendInput(&[input], std::mem::size_of::<INPUT>() as i32) } {
            1 => Ok(()),
            _ => Err("Windows took no mouse input".to_string()),
        }
    }

    async fn click(&self) -> Outcome<()> {
        self.mouse(MOUSEEVENTF_LEFTDOWN)?;
        tokio::time::sleep(SHORT).await;
        self.mouse(MOUSEEVENTF_LEFTUP)
    }

    fn middle_of(&self, button: Button) -> Outcome<(i32, i32)> {
        let scale = self.window.scale_factor().map_err(text)?;
        let width = f64::from(self.window.inner_size().map_err(text)?.width);
        let from_right = match button {
            Button::Close => 0.5,
            Button::Maximise => 1.5,
            Button::Minimise => 2.5,
        };
        Ok((
            (width - from_right * BUTTON_WIDTH * scale) as i32,
            (BUTTON_MIDDLE * scale) as i32,
        ))
    }

    pub(super) async fn rest_on(&self, button: Button) -> Outcome<()> {
        let (x, y) = self.middle_of(button)?;
        // Two moves, or a pointer that is there already would not be noticed.
        self.point(x - 3, y)?;
        tokio::time::sleep(SHORT).await;
        self.point(x, y)?;
        tokio::time::sleep(ANSWER).await;
        Ok(())
    }

    pub(super) fn step_aside(&self) -> Outcome<()> {
        let size = self.window.inner_size().map_err(text)?;
        self.point(size.width as i32 / 2, size.height as i32 / 2)
    }

    /// Turns the wheel one notch down, which moves the page while its scroll bar shows.
    pub(super) async fn scroll(&self) -> Outcome<()> {
        self.step_aside()?;
        tokio::time::sleep(SHORT * 4).await;
        self.send(MOUSEEVENTF_WHEEL, -120)?;
        tokio::time::sleep(SHORT * 5).await;
        Ok(())
    }

    /// Goes to the scroll bar's thumb while it still shows, this far from the bar's right edge.
    pub(super) async fn rest_on_scroll_bar(&self, from_edge: f64) -> Outcome<(i32, i32)> {
        let scale = self.window.scale_factor().map_err(text)?;
        let bar = self.scroll_bar().await?;
        let place = (
            ((bar.right - from_edge) * scale) as i32,
            (bar.thumb * scale) as i32,
        );
        self.point(place.0 - 2, place.1)?;
        tokio::time::sleep(SHORT).await;
        self.point(place.0, place.1)?;
        tokio::time::sleep(SHORT * 5).await;
        Ok(place)
    }

    async fn scroll_bar(&self) -> Outcome<ScrollBar> {
        let answer = self.asks(SCROLL_BAR).await?;
        serde_json::from_str(&answer).map_err(|_| format!("nothing scrolls on this page: {answer}"))
    }

    async fn asks(&self, question: &str) -> Outcome<String> {
        let (tx, mut rx) = tokio::sync::mpsc::unbounded_channel();
        self.window
            .eval_with_callback(question, move |answer| {
                let _ = tx.send(answer);
            })
            .map_err(text)?;
        let answer = tokio::time::timeout(ANSWER * 3, rx.recv()).await;
        Ok(answer.ok().flatten().ok_or("the page did not answer")?)
    }

    pub(super) async fn press(&self, button: Button) -> Outcome<()> {
        self.rest_on(button).await?;
        self.click().await?;
        tokio::time::sleep(ANSWER).await;
        Ok(())
    }

    async fn drag(&self, from: (i32, i32), by: (i32, i32)) -> Outcome<()> {
        let start = on_screen(self.window.hwnd().map_err(text)?, from.0, from.1)?;
        self.point(from.0, from.1)?;
        tokio::time::sleep(SHORT * 4).await;
        self.mouse(MOUSEEVENTF_LEFTDOWN)?;
        // The page has to ask for the move first.
        tokio::time::sleep(Duration::from_millis(400)).await;
        for step in 1..=10 {
            unsafe { SetCursorPos(start.x + by.0 * step / 10, start.y + by.1 * step / 10) }
                .map_err(text)?;
            tokio::time::sleep(SHORT).await;
        }
        self.mouse(MOUSEEVENTF_LEFTUP)?;
        tokio::time::sleep(ANSWER).await;
        Ok(())
    }

    async fn double_click_top(&self) -> Outcome<()> {
        self.point(self.window.inner_size().map_err(text)?.width as i32 / 2, 12)?;
        tokio::time::sleep(SHORT * 4).await;
        self.click().await?;
        tokio::time::sleep(SHORT).await;
        self.click().await?;
        tokio::time::sleep(ANSWER).await;
        Ok(())
    }
}

/// The pointer rests on Close, which the page paints red then, video behind it or not.
pub(super) fn close_is_red(photo: &Photo, scale: f64) -> Check {
    let x = photo.width - (40.0 * scale) as usize;
    let at = ((8.0 * scale) as usize * photo.width + x) * 3;
    let seen = [photo.rgb[at], photo.rgb[at + 1], photo.rgb[at + 2]];
    let red = [196u8, 43, 28];
    Check {
        name: "shell-over-video",
        ok: (0..3).all(|i| seen[i].abs_diff(red[i]) <= 12),
        detail: format!("{seen:?}"),
    }
}

/// The page's tallest part that scrolls, in CSS pixels.
#[derive(serde::Deserialize)]
struct ScrollBar {
    top: f64,
    right: f64,
    /// The middle of the thumb.
    thumb: f64,
}

const SCROLL_BAR: &str = r#"(() => {
  const root = document.scrollingElement;
  const scrolls = [root, ...document.querySelectorAll("*")].filter((e) =>
    e.scrollHeight > e.clientHeight + 1 &&
    (e === root || /auto|scroll/.test(getComputedStyle(e).overflowY)));
  scrolls.sort((a, b) => b.clientHeight - a.clientHeight);
  const e = scrolls[0];
  if (!e) return null;
  const box = e === root ? { top: 0, right: innerWidth } : e.getBoundingClientRect();
  const middle = (e.scrollTop + e.clientHeight / 2) / e.scrollHeight;
  return { top: e.scrollTop, right: box.right, thumb: box.top + middle * e.clientHeight };
})()"#;

/// Drags the scroll bar's thumb up. It is thin and lies against the edge that also resizes the
/// window, so each distance a person would aim at is tried: 3 px is on the line as it is drawn.
pub(super) async fn try_scroll_bar(
    hands: &Hands<'_>,
    out: &std::path::Path,
    checks: &mut Vec<Check>,
) -> Outcome<()> {
    let window = hands.window;
    let before = (
        window.outer_position().map_err(text)?,
        window.inner_size().map_err(text)?,
    );
    let (mut all, mut seen) = (true, Vec::new());
    for from_edge in [3.0, 6.0, 8.0, 10.0] {
        hands.scroll().await?;
        hands.scroll().await?;
        let from = hands.scroll_bar().await?.top;
        let place = hands.rest_on_scroll_bar(from_edge).await?;
        hands.drag(place, (0, -60)).await?;
        let to = hands.scroll_bar().await?.top;
        all &= from - to > 30.0;
        seen.push(format!("{from_edge} px at {place:?}: {from:.0} to {to:.0}"));
    }
    let after = (
        window.outer_position().map_err(text)?,
        window.inner_size().map_err(text)?,
    );
    checks.push(Check::new(
        "scroll-bar-drag",
        all && after == before,
        format!("{}; window {before:?} to {after:?}", seen.join(", ")),
    ));
    if !all {
        why_not(hands, out).await?;
    }
    Ok(())
}

/// How many pixels of a row's last 14 are not the page's ground: 0 for a bar that has faded.
fn bar_width(photo: &Photo, row: usize) -> usize {
    let grey = |x: usize| photo.rgb[(row * photo.width + x) * 3];
    let ground = grey(photo.width - 20);
    (photo.width - 14..photo.width)
        .filter(|x| grey(*x).abs_diff(ground) > 40)
        .count()
}

/// Under which conditions the scroll bar is found. Every try but the marked ones starts with the
/// page loaded anew, so that one can't carry over to the next.
async fn why_not(hands: &Hands<'_>, out: &std::path::Path) -> Outcome<()> {
    const OVER: &str = r#"[...document.querySelectorAll("body *")].filter((e) => {
        const box = e.getBoundingClientRect();
        return box.left <= innerWidth - 6 && box.right > innerWidth - 6 && box.top < 367 && box.bottom > 367;
      }).map((e) => {
        const s = getComputedStyle(e);
        return [e.tagName, String(e.className?.baseVal ?? e.className).slice(0, 50), s.position, s.zIndex,
          s.pointerEvents, s.opacity, s.visibility, s.willChange, s.transform, s.backdropFilter].join("|");
      })"#;
    const RELOAD: &str = "location.reload()";
    const WAIT: &str = "";
    const HIDE: &str = "window.hide = (...names) => names.forEach((name) =>
        document.querySelectorAll(name).forEach((e) => (e.style.display = 'none')));";
    let tries = [
        ("first", None, ""),
        ("reloaded", Some(RELOAD), ""),
        ("waited", Some(WAIT), ""),
        ("by-hand", Some(RELOAD), ""),
        ("by-hand-later", None, ""),
        (
            "edges-off-and-on",
            Some(RELOAD),
            "hide('.window-edges'); setTimeout(() => (document.querySelector('.window-edges').style.display = ''), 200)",
        ),
        ("no-edges", Some(RELOAD), "hide('.window-edges')"),
        ("no-east-edge", Some(RELOAD), "hide('.window-edges > :nth-child(4)')"),
        ("no-buttons", Some(RELOAD), "hide('.window-buttons')"),
        ("no-pane", Some(RELOAD), "hide('.shell-pane', '.shell-buttons')"),
        (
            "edges-in-one",
            Some(RELOAD),
            "document.querySelectorAll('.window-edges > *').forEach((e) => (e.style.willChange = 'auto'))",
        ),
    ];
    for (name, start, change) in tries {
        if let Some(start) = start {
            hands.window.eval(start).map_err(text)?;
            let pause = if start.is_empty() { 25 } else { 7 };
            tokio::time::sleep(Duration::from_secs(pause)).await;
        }
        hands
            .window
            .eval(format!("{HIDE} {change}"))
            .map_err(text)?;
        tokio::time::sleep(ANSWER).await;
        let above = hands.scroll_bar().await?.top;
        for _ in 0..3 {
            hands.scroll().await?;
        }
        let bar = hands.scroll_bar().await?;
        let from = bar.top;
        if name.starts_with("by-hand") {
            // A hand goes there, it does not jump.
            for step in 0..=24 {
                hands.point(
                    480 + (954 - 480) * step / 24,
                    320 + (bar.thumb as i32 - 320) * step / 24,
                )?;
                tokio::time::sleep(Duration::from_millis(16)).await;
            }
        }
        let place = hands.rest_on_scroll_bar(6.0).await?;
        let photo = super::run::photo(hands.window)?;
        super::run::save(&photo, &out.join(format!("bar-{name}.png")))?;
        let width = bar_width(&photo, place.1 as usize);
        hands.drag(place, (0, -60)).await?;
        let to = hands.scroll_bar().await?.top;
        eprintln!(
            "[harbor::smoke] {name}: the wheel {above:.0} to {from:.0}, bar {width} px wide, the drag {from:.0} to {to:.0}"
        );
        let over = hands.asks(OVER).await?;
        eprintln!("[harbor::smoke]   over it: {over}");
    }
    hands.window.eval(RELOAD).map_err(text)?;
    tokio::time::sleep(Duration::from_secs(7)).await;
    Ok(())
}

/// Everything but Close, which ends the run.
pub(super) async fn try_window(hands: &Hands<'_>, checks: &mut Vec<Check>) -> Outcome<()> {
    let window = hands.window;
    let mut note = |name, ok, detail| checks.push(Check { name, ok, detail });
    let maximised = || window.is_maximized().map_err(text);

    hands.press(Button::Maximise).await?;
    let on = maximised()?;
    note("maximise-button", on, format!("maximised {on}"));
    hands.press(Button::Maximise).await?;
    let on = maximised()?;
    note("restore-button", !on, format!("maximised {on}"));

    window
        .set_position(PhysicalPosition { x: 40, y: 40 })
        .map_err(text)?;
    tokio::time::sleep(ANSWER).await;
    let before = window.outer_position().map_err(text)?;
    let middle = window.inner_size().map_err(text)?.width as i32 / 2;
    hands.drag((middle, 12), (90, 60)).await?;
    let after = window.outer_position().map_err(text)?;
    let moved = (after.x - before.x, after.y - before.y);
    let near = (moved.0 - 90).abs() <= 12 && (moved.1 - 60).abs() <= 12;
    note("drag", near, format!("moved by {moved:?}, wanted (90, 60)"));

    hands.double_click_top().await?;
    let on = maximised()?;
    note("double-click", on, format!("maximised {on}"));
    hands.double_click_top().await?;
    let on = maximised()?;
    note("double-click-back", !on, format!("maximised {on}"));

    let before = window.inner_size().map_err(text)?;
    let edge = (before.width as i32 - 2, before.height as i32 / 2);
    hands.drag(edge, (-120, 0)).await?;
    let after = window.inner_size().map_err(text)?;
    let shrunk = before.width as i32 - after.width as i32;
    note(
        "edge-resize",
        (shrunk - 120).abs() <= 12 && after.height == before.height,
        format!("{before:?} to {after:?}"),
    );

    hands.press(Button::Minimise).await?;
    let on = window.is_minimized().map_err(text)?;
    note("minimise-button", on, format!("minimised {on}"));
    window.unminimize().map_err(text)?;
    crate::windows_shell::force_show_foreground(window);
    tokio::time::sleep(ANSWER).await;
    Ok(())
}

/// Presses Close and lets Harbor end by itself; that it has to be stopped is a failure.
pub(super) async fn close(app: &AppHandle, hands: &Hands<'_>) {
    if let Err(error) = hands.press(Button::Close).await {
        eprintln!("[harbor::smoke] close: {error}");
    }
    tokio::time::sleep(Duration::from_secs(10)).await;
    eprintln!("[harbor::smoke] Close did not end Harbor");
    app.exit(3);
}
