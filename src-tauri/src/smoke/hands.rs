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

    /// Rests where a scroll bar at the window's right edge is, clear of the edge itself.
    pub(super) async fn rest_on_scroll_bar(&self) -> Outcome<()> {
        let scale = self.window.scale_factor().map_err(text)?;
        let size = self.window.inner_size().map_err(text)?;
        self.point(
            size.width as i32 - (8.0 * scale) as i32,
            size.height as i32 / 3,
        )?;
        tokio::time::sleep(ANSWER).await;
        Ok(())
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
