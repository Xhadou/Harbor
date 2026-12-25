use std::sync::atomic::{AtomicBool, Ordering};
use tauri::{AppHandle, Emitter, Manager, WebviewUrl, WebviewWindowBuilder};

/// Distinct from pip.rs's `harbor-pip`, which is an HTML5 element that re-opens the
/// URL. This one hosts the live mpv surface instead.
pub const PIP_LABEL: &str = "harbor-video-pip";

#[derive(Default)]
pub struct PipWindowState {
    pub active: AtomicBool,
    transition: tokio::sync::Mutex<()>,
}

#[cfg(windows)]
pub(crate) fn is_active(app: &AppHandle) -> bool {
    app.state::<PipWindowState>().active.load(Ordering::SeqCst)
}

/// Moves the picture to another window; mpv keeps decoding throughout.
async fn move_video(app: &AppHandle, from: &str, to: &str) -> Result<(), String> {
    #[cfg(windows)]
    {
        crate::pip_window_win::move_video(app, from, to)
    }
    #[cfg(target_os = "macos")]
    {
        let _ = from;
        retarget_render(app, to).await
    }
    #[cfg(not(any(windows, target_os = "macos")))]
    {
        let _ = (app, from, to);
        Err("picture in picture is not available here".into())
    }
}

/// Moves the render target to `label`'s window without touching the mpv core, so the
/// decoder, the buffers and the position all survive the move.
#[cfg(target_os = "macos")]
async fn retarget_render(app: &AppHandle, label: &str) -> Result<(), String> {
    let mpv_state = app.state::<crate::mpv::MpvState>();
    let ctx_addr = mpv_state
        .ctx_addr()
        .await
        .ok_or_else(|| "no running mpv session".to_string())?;

    let window = app
        .get_webview_window(label)
        .ok_or_else(|| format!("{label} window missing"))?;

    let ns_window_ptr = window
        .ns_window()
        .map_err(|e| format!("ns_window: {e:?}"))? as i64;
    let edr = crate::mpv::mac_edr_active();
    let (tx, rx) = std::sync::mpsc::sync_channel::<Result<(), String>>(1);
    let _ = app.run_on_main_thread(move || {
        let res = match std::ptr::NonNull::new(ctx_addr as *mut libmpv2_sys::mpv_handle) {
            // install replaces any stale embed itself, so the old host is released here.
            Some(p) => crate::mpv_render_mac::install(p, ns_window_ptr, edr),
            None => Err("null mpv ctx".into()),
        };
        let _ = tx.send(res);
    });
    match rx.recv_timeout(std::time::Duration::from_millis(3000)) {
        Ok(result) => result,
        Err(e) => Err(format!("mac render retarget timeout: {e:?}")),
    }
}

async fn ensure_pip_window(app: &AppHandle) -> Result<(), String> {
    if app.get_webview_window(PIP_LABEL).is_some() {
        return Ok(());
    }
    let app_clone = app.clone();
    // The window is built on a blocking worker, not inside the UI event loop.
    tauri::async_runtime::spawn_blocking(move || -> Result<(), String> {
        let url = WebviewUrl::App("index.html?harbor-video-pip=1".into());
        let builder = WebviewWindowBuilder::new(&app_clone, PIP_LABEL, url)
            .title("Harbor")
            .inner_size(480.0, 270.0)
            .min_inner_size(240.0, 135.0)
            .resizable(true)
            .decorations(false)
            .skip_taskbar(true)
            .shadow(false)
            .visible(false)
            // Deliberately unowned. An owned window only floats above Harbor, and this
            // has to stay above whatever the viewer switches to.
            .always_on_top(true);
        // transparent() needs macos-private-api, so only Windows sets it here. The mac
        // and GTK render paths make their own webview see-through.
        #[cfg(windows)]
        // A double click fills the screen; without this it would maximise the window as well.
        let builder = builder.transparent(true).maximizable(false);
        let builder = crate::browser_args::match_main(&app_clone, builder);
        builder.build().map_err(|e| e.to_string())?;
        Ok(())
    })
    .await
    .map_err(|e| format!("pip window worker: {e}"))??;
    #[cfg(windows)]
    if let Some(window) = app.get_webview_window(PIP_LABEL) {
        crate::windows_shell::webview::make_transparent(&window);
        if let Err(error) = crate::pip_window_win::prepare(app, &window).await {
            eprintln!("[harbor::pip] {error}");
        }
    }
    Ok(())
}

#[cfg(not(windows))]
fn place_bottom_right(pip: &tauri::WebviewWindow) -> Result<(), String> {
    use tauri::{LogicalPosition, LogicalSize};

    let scale = pip.scale_factor().unwrap_or(1.0);
    let size = LogicalSize::new(480.0_f64, 270.0_f64);
    let (mon_x, mon_y, mon_w, mon_h) = match pip.current_monitor().ok().flatten() {
        Some(m) => {
            let p = m.position().to_logical::<f64>(scale);
            let s = m.size().to_logical::<f64>(scale);
            (p.x, p.y, s.width, s.height)
        }
        None => (0.0, 0.0, 1920.0, 1080.0),
    };
    let x = (mon_x + mon_w - size.width - 24.0).clamp(mon_x, mon_x + mon_w);
    let y = (mon_y + mon_h - size.height - 56.0).clamp(mon_y, mon_y + mon_h);
    pip.set_size(size).map_err(|e| format!("set_size: {e}"))?;
    pip.set_position(LogicalPosition::new(x, y))
        .map_err(|e| format!("set_position: {e}"))?;
    Ok(())
}

#[tauri::command]
pub async fn pip_window_enter(
    app: AppHandle,
    state: tauri::State<'_, PipWindowState>,
) -> Result<(), String> {
    let _transition_guard = state.transition.lock().await;

    if state.active.load(Ordering::SeqCst) {
        return Ok(());
    }

    ensure_pip_window(&app).await?;
    let pip = app
        .get_webview_window(PIP_LABEL)
        .ok_or_else(|| "pip window missing".to_string())?;
    #[cfg(windows)]
    crate::pip_window_win::place(&app, &pip).await?;
    #[cfg(not(windows))]
    place_bottom_right(&pip)?;
    pip.show().map_err(|e| format!("show: {e}"))?;
    #[cfg(windows)]
    if let Err(error) = crate::pip_window_win::open(&app).await {
        eprintln!("[harbor::pip] {error}");
    }

    if let Err(error) = move_video(&app, "main", PIP_LABEL).await {
        let _ = pip.hide();
        return Err(error);
    }

    state.active.store(true, Ordering::SeqCst);
    let _ = app.emit_to("main", "pip://detached-entered", ());
    let _ = app.emit_to(PIP_LABEL, "pip://detached-entered", ());
    Ok(())
}

#[tauri::command]
pub async fn pip_window_exit(
    app: AppHandle,
    state: tauri::State<'_, PipWindowState>,
) -> Result<(), String> {
    let _transition_guard = state.transition.lock().await;

    if !state.active.swap(false, Ordering::SeqCst) {
        return Ok(());
    }

    if let Err(error) = move_video(&app, PIP_LABEL, "main").await {
        state.active.store(true, Ordering::SeqCst);
        return Err(error);
    }

    // The page's last report of where the video goes came while it was away.
    #[cfg(windows)]
    crate::mpv_window_win::place_again(&app);
    if let Some(pip) = app.get_webview_window(PIP_LABEL) {
        let _ = pip.hide();
    }
    let _ = app.emit_to("main", "pip://detached-exited", ());
    // The player owns the video rect, so it re-asserts the geometry it wants.
    let _ = app.emit_to("main", "harbor:mpv-refresh-geom", ());
    Ok(())
}

/// Restore floating playback to Harbor and reveal its existing main window.
#[tauri::command]
pub async fn pip_window_restore(app: AppHandle, state: tauri::State<'_, PipWindowState>) -> Result<(), String> {
    pip_window_exit(app.clone(), state).await?;
    if let Some(main) = app.get_webview_window("main") {
        main.show().map_err(|e| format!("show: {e}"))?;
        main.unminimize().map_err(|e| format!("unminimize: {e}"))?;
        main.set_focus().map_err(|e| format!("focus: {e}"))?;
    }
    Ok(())
}

/// Keeps the surface filling the frame while the viewer drags or resizes it.
#[tauri::command]
pub async fn pip_window_fit(
    app: AppHandle,
    state: tauri::State<'_, PipWindowState>,
) -> Result<(), String> {
    if !state.active.load(Ordering::SeqCst) {
        return Ok(());
    }
    #[cfg(windows)]
    crate::pip_window_win::fill_window(&app, PIP_LABEL)?;
    // The mac view follows its window's own resize.
    #[cfg(not(windows))]
    let _ = &app;
    Ok(())
}

#[tauri::command]
pub fn pip_window_active(state: tauri::State<'_, PipWindowState>) -> bool {
    state.active.load(Ordering::SeqCst)
}
