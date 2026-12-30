use std::path::Path;
use std::sync::atomic::{AtomicBool, Ordering};
use std::time::Duration;

use serde::Serialize;
use tauri::{AppHandle, Manager, PhysicalPosition, PhysicalSize, WebviewWindow};

use super::hands::{self, Button, Hands};
use super::pixels::{self, Findings, Photo};
use super::{begin, loader, places, Fault, Part, Request};
use crate::fullscreen::FullscreenState;
use crate::mpv::MpvState;
use crate::pip::PipState;

/// Long enough for the page, mpv and Windows' own animations to come to rest.
const SETTLE: Duration = Duration::from_millis(1800);
const BETWEEN_PHOTOS: Duration = Duration::from_millis(600);

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
struct Step {
    step: &'static str,
    time_pos: Option<f64>,
    vo: Option<String>,
    gpu_context: Option<String>,
    hwdec: Option<String>,
    width: u32,
    height: u32,
    scale: f64,
    maximized: bool,
    fullscreen: bool,
    /// No other window lies over this one, so the photograph is of Harbor alone.
    uncovered: bool,
    #[serde(flatten)]
    findings: Findings,
}

#[derive(Default, Serialize)]
struct Report {
    screen: Option<(u32, u32)>,
    steps: Vec<Step>,
    checks: Vec<hands::Check>,
    /// When each part of the film's beginning was done, in milliseconds (begin.rs).
    began: begin::Times,
    error: Option<String>,
}

/// Called when the page has loaded, which may happen more than once.
pub(crate) fn start(app: &AppHandle) {
    static STARTED: AtomicBool = AtomicBool::new(false);
    if STARTED.swap(true, Ordering::SeqCst) {
        return;
    }
    let request = match super::parse(std::env::args().skip(1)) {
        Ok(Some(request)) => request,
        Ok(None) => return,
        Err(error) => {
            eprintln!("[harbor::smoke] {error}");
            app.exit(2);
            return;
        }
    };
    let app = app.clone();
    tauri::async_runtime::spawn(async move {
        let mut report = Report::default();
        if let Err(error) = run(&app, &request, &mut report).await {
            eprintln!("[harbor::smoke] {error}");
            report.error = Some(error);
        }
        let saved = serde_json::to_vec_pretty(&report)
            .map_err(|e| e.to_string())
            .and_then(|json| {
                std::fs::write(request.out.join("result.json"), json).map_err(|e| e.to_string())
            });
        if let Err(error) = saved {
            eprintln!("[harbor::smoke] result not written: {error}");
        }
        eprintln!("[harbor::smoke] finished");
        match app.get_webview_window("main") {
            Some(window)
                if request.fault.is_none()
                    && request.part == Part::Picture
                    && report.error.is_none() =>
            {
                hands::close(&app, &Hands { window: &window }).await;
            }
            _ => app.exit(0),
        }
    });
}

async fn run(app: &AppHandle, request: &Request, report: &mut Report) -> Result<(), String> {
    std::fs::create_dir_all(&request.out).map_err(|e| format!("out folder: {e}"))?;
    let window = app
        .get_webview_window("main")
        .ok_or("main window missing")?;
    let monitor = window
        .current_monitor()
        .map_err(|e| e.to_string())?
        .ok_or("no monitor")?;
    let screen = *monitor.size();
    report.screen = Some((screen.width, screen.height));
    if request.part == Part::Places {
        return places::run(app, &window, request, &mut report.checks).await;
    }
    if request.part == Part::Loader {
        return loader::run(app, &window, request, &mut report.checks).await;
    }
    let scale = window.scale_factor().map_err(|e| e.to_string())?;
    let size = |share: f64| PhysicalSize {
        width: ((f64::from(screen.width) * share) as u32).max((960.0 * scale) as u32),
        height: ((f64::from(screen.height) * share) as u32).max((600.0 * scale) as u32),
    };
    let text = |e: tauri::Error| e.to_string();

    window.set_size(size(0.7)).map_err(text)?;
    let watch = play(app, &window, request).await?;
    let mut take = Take {
        app,
        window: &window,
        request,
        report,
    };
    take.photograph("play").await?;
    let hands = Hands { window: &window };
    if request.fault.is_none() {
        take.shell_over_video(&hands).await?;
    }

    window.set_size(size(0.85)).map_err(text)?;
    take.photograph("resize").await?;

    window.maximize().map_err(text)?;
    take.photograph("maximise").await?;
    window.unmaximize().map_err(text)?;
    take.photograph("unmaximise").await?;

    let full = || app.state::<FullscreenState>();
    crate::fullscreen::window_fullscreen_enter(app.clone(), full()).await?;
    take.photograph("fullscreen").await?;
    crate::fullscreen::window_fullscreen_exit(app.clone(), full(), None).await?;
    take.photograph("leave-fullscreen").await?;

    window.minimize().map_err(text)?;
    tokio::time::sleep(SETTLE).await;
    if !window.is_minimized().map_err(text)? {
        return Err("the window did not minimise".to_string());
    }
    window.unminimize().map_err(text)?;
    take.photograph("restore").await?;

    let pip = || app.state::<PipState>();
    crate::pip::window_pip_enter(app.clone(), pip()).await?;
    take.photograph("picture-in-picture").await?;
    crate::pip::window_pip_exit(app.clone(), pip()).await?;
    take.photograph("leave-picture-in-picture").await?;

    crate::mpv::mpv_stop(app.clone(), app.state::<MpvState>()).await?;
    take.photograph("stop").await?;
    take.report.began = watch.times();
    if request.fault.is_some() {
        return Ok(());
    }

    window.eval(SHOW_APP).map_err(text)?;
    hands.step_aside()?;
    tokio::time::sleep(SETTLE).await;
    save(&photo(&window)?, &request.out.join("app.png"))?;
    hands.rest_on(Button::Maximise).await?;
    save(&photo(&window)?, &request.out.join("maximise-hover.png"))?;

    // The page is made too tall for the window, so that it scrolls: by itself the sign-in page fits
    // the smallest one. Whether the bars look right is for the eye.
    let smallest = tauri::LogicalSize::new(960.0, 600.0);
    window.set_size(smallest).map_err(text)?;
    hands.asks(MAKE_TALL).await?;
    tokio::time::sleep(SETTLE).await;
    hands.scroll().await?;
    save(&photo(&window)?, &request.out.join("scrolling.png"))?;
    hands.rest_on_scroll_bar(8.0).await?;
    save(&photo(&window)?, &request.out.join("scroll-bar.png"))?;
    hands::try_scroll_bar(&hands, &mut take.report.checks).await?;
    hands::try_edge_beside_scroll_bar(&hands, &mut take.report.checks).await?;
    window.set_size(size(0.85)).map_err(text)?;
    tokio::time::sleep(SETTLE).await;
    hands::try_window(&hands, &mut take.report.checks).await
}

/// Lies in what the page itself scrolls in, and moves nothing that is there.
const MAKE_TALL: &str = r#"(() => {
  const page = document.querySelector(".account-gate") ?? document.body;
  const tall = document.createElement("div");
  tall.dataset.smoke = "";
  tall.style.cssText = "position:absolute;top:0;left:0;width:1px;height:160vh;pointer-events:none";
  page.append(tall);
  return page.scrollHeight > page.clientHeight;
})()"#;

/// Puts the app back that `control_page` hid. The shell measures its buttons on a resize.
const SHOW_APP: &str = r#"(() => {
  document.querySelectorAll("[data-smoke]").forEach((element) => element.remove());
  delete document.documentElement.dataset.mpvEmbed;
  dispatchEvent(new Event("resize"));
})()"#;

/// Clears the page away and starts the clip under it.
pub(super) async fn play(
    app: &AppHandle,
    window: &WebviewWindow,
    request: &Request,
) -> Result<begin::Watch, String> {
    window
        .set_position(PhysicalPosition { x: 0, y: 0 })
        .map_err(|e| e.to_string())?;
    window.eval(control_page()).map_err(|e| e.to_string())?;
    let args = serde_json::json!({
        "url": request.clip,
        "embed": true,
        "extraOptions": "keepaspect=no",
    });
    let args = serde_json::from_value(args).map_err(|e| e.to_string())?;
    let watch = begin::watch(app, window, request.out.clone());
    crate::mpv::mpv_start(app.clone(), app.state::<MpvState>(), args).await?;
    watch.note("asked");
    tokio::time::sleep(SETTLE).await;
    Ok(watch)
}

struct Take<'a> {
    app: &'a AppHandle,
    window: &'a WebviewWindow,
    request: &'a Request,
    report: &'a mut Report,
}

impl Take<'_> {
    async fn photograph(&mut self, step: &'static str) -> Result<(), String> {
        tokio::time::sleep(SETTLE).await;
        if let Some(fault) = self.request.fault {
            break_video(self.app, fault)?;
            tokio::time::sleep(BETWEEN_PHOTOS).await;
        }
        let text = |e: tauri::Error| e.to_string();
        // The page's own settings switch this off again, so it is asked for each time.
        self.window.set_always_on_top(true).map_err(text)?;
        crate::windows_shell::force_show_foreground(self.window);
        tokio::time::sleep(BETWEEN_PHOTOS).await;
        let first = photo(self.window)?;
        tokio::time::sleep(BETWEEN_PHOTOS).await;
        let second = photo(self.window)?;
        let scale = self.window.scale_factor().map_err(text)?;
        save(&second, &self.request.out.join(format!("{step}.png")))?;
        let step = Step {
            step,
            time_pos: self.property("time-pos").await.and_then(|v| v.as_f64()),
            vo: self.word("current-vo").await,
            gpu_context: self.word("current-gpu-context").await,
            hwdec: self.word("hwdec-current").await,
            width: second.width as u32,
            height: second.height as u32,
            scale,
            maximized: self.window.is_maximized().map_err(text)?,
            fullscreen: self.window.is_fullscreen().map_err(text)?,
            uncovered: hands::uncovered(self.window)?,
            findings: pixels::study(&first, &second, scale),
        };
        self.report.steps.push(step);
        Ok(())
    }

    /// The page's own shell over the video: the pointer on Close turns it red.
    async fn shell_over_video(&mut self, hands: &Hands<'_>) -> Result<(), String> {
        let shell = |on: bool| {
            let script = format!(
                "document.documentElement.toggleAttribute('data-smoke-shell', {on}); \
                 dispatchEvent(new Event('resize'))"
            );
            self.window.eval(script).map_err(|e| e.to_string())
        };
        shell(true)?;
        hands.rest_on(Button::Close).await?;
        let seen = photo(self.window)?;
        save(&seen, &self.request.out.join("shell-over-video.png"))?;
        let scale = self.window.scale_factor().map_err(|e| e.to_string())?;
        self.report.checks.push(hands::close_is_red(&seen, scale));
        hands.step_aside()?;
        shell(false)
    }

    async fn property(&self, name: &str) -> Option<serde_json::Value> {
        crate::mpv::mpv_get_property(self.app.state::<MpvState>(), name.to_string())
            .await
            .ok()
    }

    async fn word(&self, name: &str) -> Option<String> {
        self.property(name)
            .await
            .and_then(|value| value.as_str().map(str::to_string))
    }
}

/// Clears the page away the way the player does, leaves the window see-through, draws one bar
/// and one half-transparent panel, and reports the window's size as the player does.
fn control_page() -> String {
    let [r, g, b] = pixels::BAR_COLOUR;
    let side = pixels::BAR_MARGIN * 100.0;
    let (bottom, height) = (pixels::BAR_BOTTOM, pixels::BAR_HEIGHT);
    format!(
        r#"(() => {{
  document.documentElement.dataset.mpvEmbed = "1";
  const style = document.createElement("style");
  style.dataset.smoke = "";
  style.textContent = `
    body > :not([data-smoke]):not(.windows-shell),
    html:not([data-smoke-shell]) .windows-shell {{ display: none !important; }}`;
  document.head.append(style);
  const add = (css, text) => {{
    const element = document.createElement("div");
    element.dataset.smoke = "";
    element.style.cssText = "position:fixed;z-index:2147483647;" + css;
    element.textContent = text;
    document.body.append(element);
  }};
  add("left:{side}%;right:{side}%;bottom:{bottom}px;height:{height}px;background:rgb({r},{g},{b})", "");
  add("left:{side}%;top:40px;padding:16px;font:600 20px sans-serif;color:#fff;background:rgba(0,0,0,.5)", "Page over the video");
  const place = () => {{
    const geom = {{
      cssLeft: 0, cssTop: 0, cssWidth: innerWidth, cssHeight: innerHeight,
      cssViewW: innerWidth, cssViewH: innerHeight,
    }};
    window.__TAURI_INTERNALS__.invoke("mpv_set_geometry", {{ geom }}).catch(() => {{}});
  }};
  addEventListener("resize", place);
  place();
}})()"#
    )
}

fn break_video(app: &AppHandle, fault: Fault) -> Result<(), String> {
    use windows::Win32::Foundation::HWND;
    use windows::Win32::UI::WindowsAndMessaging::{
        SetWindowPos, HWND_TOP, SWP_NOACTIVATE, SWP_NOMOVE, SWP_NOSIZE,
    };
    match fault {
        Fault::VideoHidden => crate::mpv_window_win::set_visible(app, false),
        Fault::VideoOnTop => {
            let main = crate::mpv_window_win::main_hwnd(app).ok_or("main window missing")?;
            for video in crate::mpv_window_win::video_children(HWND(main as *mut _)) {
                let flags = SWP_NOACTIVATE | SWP_NOMOVE | SWP_NOSIZE;
                unsafe { SetWindowPos(video, Some(HWND_TOP), 0, 0, 0, 0, flags) }
                    .map_err(|e| e.to_string())?;
            }
            Ok(())
        }
    }
}

/// Copies the window's inside from the screen itself, so it holds what a person would see:
/// the page, the video and whatever Windows made of the two.
pub(super) fn photo(window: &WebviewWindow) -> Result<Photo, String> {
    use windows::Win32::Foundation::{POINT, RECT};
    use windows::Win32::Graphics::Gdi::{
        BitBlt, ClientToScreen, CreateCompatibleBitmap, CreateCompatibleDC, DeleteDC, DeleteObject,
        GetDC, GetDIBits, ReleaseDC, SelectObject, BITMAPINFO, BITMAPINFOHEADER, BI_RGB,
        CAPTUREBLT, DIB_RGB_COLORS, SRCCOPY,
    };
    use windows::Win32::UI::WindowsAndMessaging::GetClientRect;

    let hwnd = window.hwnd().map_err(|e| e.to_string())?;
    let mut client = RECT::default();
    let mut origin = POINT::default();
    unsafe {
        GetClientRect(hwnd, &mut client).map_err(|e| e.to_string())?;
        if !ClientToScreen(hwnd, &mut origin).as_bool() {
            return Err("window position unknown".to_string());
        }
    }
    let (width, height) = (client.right, client.bottom);
    if width <= 0 || height <= 0 {
        return Err("the window has no inside".to_string());
    }
    let mut info = BITMAPINFO {
        bmiHeader: BITMAPINFOHEADER {
            biSize: std::mem::size_of::<BITMAPINFOHEADER>() as u32,
            biWidth: width,
            // Negative: rows from the top.
            biHeight: -height,
            biPlanes: 1,
            biBitCount: 32,
            biCompression: BI_RGB.0,
            ..Default::default()
        },
        ..Default::default()
    };
    let mut bgra = vec![0u8; width as usize * height as usize * 4];
    let (copied, rows) = unsafe {
        let screen = GetDC(None);
        let memory = CreateCompatibleDC(Some(screen));
        let bitmap = CreateCompatibleBitmap(screen, width, height);
        let before = SelectObject(memory, bitmap.into());
        let copied = BitBlt(
            memory,
            0,
            0,
            width,
            height,
            Some(screen),
            origin.x,
            origin.y,
            SRCCOPY | CAPTUREBLT,
        );
        SelectObject(memory, before);
        let rows = GetDIBits(
            memory,
            bitmap,
            0,
            height as u32,
            Some(bgra.as_mut_ptr().cast()),
            &mut info,
            DIB_RGB_COLORS,
        );
        let _ = DeleteObject(bitmap.into());
        let _ = DeleteDC(memory);
        ReleaseDC(None, screen);
        (copied, rows)
    };
    copied.map_err(|e| format!("screen not copied: {e}"))?;
    if rows != height {
        return Err("screen copy incomplete".to_string());
    }
    Ok(Photo {
        width: width as usize,
        height: height as usize,
        rgb: bgra
            .chunks_exact(4)
            .flat_map(|pixel| [pixel[2], pixel[1], pixel[0]])
            .collect(),
    })
}

pub(super) fn save(photo: &Photo, path: &Path) -> Result<(), String> {
    image::save_buffer(
        path,
        &photo.rgb,
        photo.width as u32,
        photo.height as u32,
        image::ExtendedColorType::Rgb8,
    )
    .map_err(|e| format!("{}: {e}", path.display()))
}
