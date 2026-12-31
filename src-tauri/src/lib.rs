// Modules that build on every target, desktop and Android alike. Nothing in
// here may reach a `#[cfg(desktop)]` tauri API: every Window setter (show,
// hide, close, set_size, set_position, set_focus, set_always_on_top,
// start_dragging, set_icon) is desktop-only in tauri 2, and so are
// `tauri::menu` and `tauri::tray`. The getters are not, which is why
// display geometry reads are fine and display geometry writes are not.
mod binary_lookup;
mod cast_hls;
mod cast_subs;
#[cfg(desktop)]
mod context_review;
mod crash_report;
mod download;
mod download_file_policy;
mod download_files;
mod fonts;
mod gamepad;
mod host;
mod http_fetch;
mod http_redirect;
#[cfg(any(windows, test))]
#[cfg_attr(not(windows), allow(dead_code))]
mod launch_action;
#[cfg(any(windows, test))]
#[cfg_attr(not(windows), allow(dead_code))]
mod link_rules;
mod local_lib;
mod log_privacy;
mod media_server;
mod playback_redirect;
mod power;
mod process_output;
mod proc_guard;
mod proc_mem;
#[cfg(windows)]
mod proc_mem_win;
mod secret_vault;
mod settings_store;
#[cfg(all(desktop, any(test, all(windows, feature = "smoke"))))]
#[cfg_attr(not(all(windows, feature = "smoke")), allow(dead_code))]
mod smoke;
mod storage;
mod stream_proxy;
mod streams;
mod stremio_auth;
mod subtitle_credentials;
mod temp_prune;
mod thumb_cache;
mod torrent_engine;
mod transcode;
mod usage;
mod web_server;
#[cfg(all(desktop, any(windows, test)))]
#[cfg_attr(not(windows), allow(dead_code))]
mod window_opening;
#[cfg(all(desktop, any(windows, test)))]
#[cfg_attr(not(windows), allow(dead_code))]
mod window_rect;

// Desktop-only. Each of these either drives a window, drives a tray or menu,
// links libmpv, or exists purely to serve one of those. `desktop` is a cfg
// alias emitted by tauri-build, so on macOS the predicate
// is a compile-time true and the compiler sees exactly the tree it saw before.
#[cfg(desktop)]
mod airplay;
#[cfg(desktop)]
mod anime4k;
#[cfg(desktop)]
mod app_icon;
#[cfg(desktop)]
mod app_update;
#[cfg(desktop)]
mod asr_model;
#[cfg(desktop)]
mod browser;
mod browser_args;
#[cfg(desktop)]
mod native_module;
#[cfg(desktop)]
mod captions;
#[cfg(desktop)]
mod cast;
#[cfg(desktop)]
mod cast_server;
#[cfg(desktop)]
mod cf_relay;
#[cfg(desktop)]
mod cf_solver;
#[cfg(desktop)]
mod desktop_notify;
#[cfg(desktop)]
mod discord_rp;
#[cfg(desktop)]
mod display_fit;
#[cfg(windows)]
mod window_placement;
#[cfg(windows)]
mod windows_shell;
#[cfg(desktop)]
#[cfg(any(target_os = "macos", windows))]
mod ytdlp_unpacked;
#[cfg(desktop)]
mod ytdlp_update;
#[cfg(desktop)]
mod dlna;
#[cfg(desktop)]
mod dvr;
#[cfg(desktop)]
mod external_player;
#[cfg(desktop)]
mod fullscreen;
#[cfg(desktop)]
mod harbor_lan;
mod install_features;
#[cfg(target_os = "macos")]
mod mac_native;
#[cfg(desktop)]
mod media_controls;
#[cfg(windows)]
mod media_controls_win;
#[cfg(all(desktop, any(windows, test)))]
#[cfg_attr(not(windows), allow(dead_code))]
mod media_panel_win;
#[cfg(desktop)]
mod modal_overlay;
#[cfg(desktop)]
mod mpv;
#[cfg(desktop)]
mod mpv_http;
#[cfg(desktop)]
mod mpv_preload;
// The parts that need no Windows are tested on every system.
#[cfg(all(desktop, any(windows, test)))]
#[cfg_attr(not(windows), allow(dead_code))]
mod mpv_resume_win;
#[cfg(windows)]
mod mpv_session_win;
#[cfg(all(desktop, any(windows, test)))]
#[cfg_attr(not(windows), allow(dead_code))]
mod awake;
#[cfg(all(desktop, any(windows, test)))]
#[cfg_attr(not(windows), allow(dead_code))]
mod picture_watch;
#[cfg(all(desktop, any(windows, test)))]
#[cfg_attr(not(windows), allow(dead_code))]
mod mpv_window_win;
#[cfg(target_os = "macos")]
mod mpv_render_mac;
#[cfg(desktop)]
mod pip;
#[cfg(target_os = "macos")]
mod cursor_mac;
#[cfg(target_os = "macos")]
mod pip_mac;
#[cfg(desktop)]
mod pip_window;
#[cfg(windows)]
mod pip_win;
#[cfg(windows)]
mod pip_window_win;
#[cfg(desktop)]
mod profile_audio;
#[cfg(desktop)]
mod roku;
#[cfg(desktop)]
mod shaders;
#[cfg(desktop)]

// Release builds register the single-instance plugin (see `run`); dev builds
// leave it out so they can run beside the installed app, and only name it here.
#[cfg(all(debug_assertions, not(any(target_os = "android", target_os = "ios"))))]
use tauri_plugin_single_instance as _;
#[cfg(desktop)]
mod indexed_mkv_subtitles;
#[cfg(desktop)]
mod sub_extract;
#[cfg(desktop)]
mod subsync;
#[cfg(desktop)]
mod svp;
#[cfg(desktop)]
mod thumbs;
#[cfg(desktop)]
mod trailer;
#[cfg(desktop)]
mod trailer_sidecar;
#[cfg(desktop)]
mod tray;

// http_fetch calls crate::cf_solver on the challenge path, and the real solver
// needs a hidden webview window that Android does not have. Rather than edit
// http_fetch, mobile binds the same module name to a stub that reports the
// capability as absent instead of pretending it succeeded.
#[cfg(mobile)]
#[path = "cf_solver_mobile.rs"]
mod cf_solver;
#[cfg(mobile)]
mod mobile;
// Android P2P policy. torrent_engine picks up engine_dir, new_session and the
// DHT rate from here behind the same cfg, so leaving this undeclared silently
// reverts Android to the desktop tuning: payloads into a cacheDir the OS
// reclaims mid-stream, and 400 DHT qps that fills a home router's NAT table.
#[cfg(target_os = "android")]
mod p2p_android;

#[cfg(desktop)]
pub(crate) fn release_stremio_scheme(app: &tauri::AppHandle) {
    // On Windows the switch in Settings holds while Loaf is closed too, and `unregister`
    // would delete Stremio's own entry (windows_shell/links.rs).
    if cfg!(any(windows, feature = "context-review")) {
        return;
    }
    use std::io::Write;
    use tauri_plugin_deep_link::DeepLinkExt;
    let msg = match app.deep_link().unregister("stremio") {
        Ok(()) => "[harbor::deeplink] released stremio:// on shutdown".to_string(),
        Err(e) => format!("[harbor::deeplink] could not release stremio://: {}", e),
    };
    let _ = writeln!(std::io::stderr(), "{}", msg);
}

#[cfg(desktop)]
pub(crate) fn shutdown_services(app: &tauri::AppHandle) {
    settings_store::finish_writes();
    release_stremio_scheme(app);
    native_module::shutdown();
    thumbs::shutdown(app);
    dvr::shutdown(app);
    stream_proxy::shutdown(app);
    cast_server::stop();
    torrent_engine::stop();
    discord_rp::shutdown(app);
    #[cfg(desktop)]
    external_player::shutdown();
    temp_prune::clear_session_playback_cache();
    crash_report::mark_clean_exit();
}

#[cfg(desktop)]
pub static CLOSE_FLUSH_DONE: std::sync::atomic::AtomicBool =
    std::sync::atomic::AtomicBool::new(false);
#[cfg(desktop)]
#[tauri::command]
fn harbor_flush_done() {
    CLOSE_FLUSH_DONE.store(true, std::sync::atomic::Ordering::SeqCst);
}

/// The page's entry script calls this as it starts. The window is otherwise shown when the
/// page has finished loading (`on_page_load` below), and "finished" waits for every file
/// the page has asked for by then, which now includes files it fetches beside its script
/// and, on a quick start, the first pictures. A slow network must not hold the window back.
#[cfg(desktop)]
#[tauri::command]
fn harbor_page_started(window: tauri::WebviewWindow) {
    if window.label() == "main" {
        let _ = window.show();
        #[cfg(windows)]
        windows_shell::closing::page_started(tauri::Manager::app_handle(&window));
    }
}

#[cfg(desktop)]
#[tauri::command]
fn harbor_startup_ready(window: tauri::WebviewWindow) {
    if window.label() == "main" {
        let _ = window.set_focus();
    }
}

#[cfg(desktop)]
#[tauri::command]
fn close_aux_windows(app: tauri::AppHandle) {
    use tauri::Manager;
    for (label, window) in app.webview_windows() {
        if label != "main" {
            let _ = window.close();
        }
    }
}

// Windows has its own (windows_shell/links.rs).
#[cfg(all(desktop, not(windows)))]
#[tauri::command]
async fn deeplink_set_stremio(app: tauri::AppHandle, enabled: bool) -> Result<(), String> {
    if cfg!(feature = "context-review") {
        return Ok(());
    }
    use tauri_plugin_deep_link::DeepLinkExt;
    if enabled {
        app.deep_link()
            .register("stremio")
            .map_err(|e| format!("register stremio: {}", e))?;
    } else {
        let _ = app.deep_link().unregister("stremio");
    }
    Ok(())
}

#[cfg(all(desktop, not(windows)))]
#[tauri::command]
async fn deeplink_is_stremio_registered(app: tauri::AppHandle) -> Result<bool, String> {
    if cfg!(feature = "context-review") {
        return Ok(false);
    }
    use tauri_plugin_deep_link::DeepLinkExt;
    app.deep_link()
        .is_registered("stremio")
        .map_err(|e| e.to_string())
}

#[tauri::command]
async fn save_text_file(path: String, contents: String) -> Result<(), String> {
    let target = std::path::PathBuf::from(&path);
    if let Some(parent) = target.parent() {
        if !parent.as_os_str().is_empty() {
            std::fs::create_dir_all(parent).map_err(|e| format!("create folder: {}", e))?;
        }
    }
    std::fs::write(&target, contents.as_bytes()).map_err(|e| format!("write file: {}", e))
}

#[cfg(desktop)]
const REVEAL_FAILSAFE_MS: u64 = 12_000;

#[cfg(desktop)]
fn install_reveal_failsafe(app: &tauri::AppHandle) {
    use tauri::Manager;
    let handle = app.clone();
    std::thread::spawn(move || {
        std::thread::sleep(std::time::Duration::from_millis(REVEAL_FAILSAFE_MS));
        let Some(window) = handle.get_webview_window("main") else {
            return;
        };
        if matches!(window.is_visible(), Ok(true)) {
            return;
        }
        eprintln!(
            "[harbor::reveal] page load did not finish in {REVEAL_FAILSAFE_MS}ms, showing window anyway"
        );
        let _ = window.show();
        let _ = window.unminimize();
        let _ = window.set_focus();
    });
}

#[cfg(all(desktop, not(windows)))]
fn ensure_window_on_screen(app: &tauri::AppHandle) {
    use tauri::Manager;
    let Some(window) = app.get_webview_window("main") else {
        return;
    };
    let (pos, size) = match (window.outer_position(), window.outer_size()) {
        (Ok(p), Ok(s)) => (p, s),
        _ => return,
    };
    let monitors = match window.available_monitors() {
        Ok(m) if !m.is_empty() => m,
        _ => return,
    };
    let ww = size.width as i32;
    let wh = size.height as i32;
    let on_screen = monitors.iter().any(|m| {
        let mp = m.position();
        let ms = m.size();
        pos.x < mp.x + ms.width as i32
            && pos.x + ww > mp.x
            && pos.y < mp.y + ms.height as i32
            && pos.y + wh > mp.y
    });
    if on_screen {
        return;
    }
    let target = window
        .primary_monitor()
        .ok()
        .flatten()
        .or_else(|| monitors.into_iter().next());
    let Some(mon) = target else {
        return;
    };
    let mp = mon.position();
    let ms = mon.size();
    let cx = mp.x + (ms.width as i32 - ww).max(0) / 2;
    let cy = mp.y + (ms.height as i32 - wh).max(0) / 2;
    let _ = window.set_position(tauri::PhysicalPosition::new(cx, cy));
    eprintln!(
        "[harbor::window] launched off-screen; recentered to {},{}",
        cx, cy
    );
}

#[cfg(desktop)]
const MEDIA_EXTS: &[&str] = &[
    "mkv", "mp4", "avi", "mov", "webm", "m4v", "ts", "m2ts", "mpg", "mpeg", "wmv", "flv", "ogv",
    "3gp",
];

#[cfg(desktop)]
fn media_file_from_args(args: &[String]) -> Option<String> {
    for a in args {
        let lower = a.to_lowercase();
        if MEDIA_EXTS.iter().any(|e| lower.ends_with(&format!(".{e}")))
            && std::path::Path::new(a).is_file()
        {
            return Some(a.clone());
        }
    }
    None
}

static PENDING_OPEN_FILE: std::sync::OnceLock<std::sync::Mutex<Option<String>>> =
    std::sync::OnceLock::new();

fn pending_open_file() -> &'static std::sync::Mutex<Option<String>> {
    PENDING_OPEN_FILE.get_or_init(|| std::sync::Mutex::new(None))
}

#[tauri::command]
fn harbor_take_pending_file() -> Option<String> {
    pending_open_file().lock().ok().and_then(|mut g| g.take())
}

// Android runs an entirely separate builder in `mobile.rs`. Desktop keeps this
// one verbatim: the `cfg_attr(mobile, ...)` that used to sit here expanded to
// nothing on desktop, so the emitted code is unchanged.
#[cfg(mobile)]
#[tauri::mobile_entry_point]
pub fn run() {
    mobile::run();
}

#[cfg(all(feature = "smoke", not(debug_assertions)))]
compile_error!("the smoke feature is for the playback check only and never goes in a release");

#[cfg(desktop)]
pub fn run() {
    #[cfg(windows)]
    windows_shell::own_temp::use_own_folder();
    #[cfg_attr(not(windows), allow(unused_mut))]
    let mut context = tauri::generate_context!();
    #[cfg(windows)]
    windows_shell::webview::use_overlay_scroll_bars(context.config_mut());
    #[cfg(windows)]
    windows_shell::links::know_all_schemes(context.config_mut());
    context_review::prepare(context.config()).expect("unsafe context review configuration");
    #[cfg(windows)]
    windows_shell::jump_list::name_process(&context.config().identifier);
    if !cfg!(feature = "context-review") {
        let args: Vec<String> = std::env::args().skip(1).collect();
        if let Some(p) = media_file_from_args(&args) {
            if let Ok(mut g) = pending_open_file().lock() {
                *g = Some(p);
            }
        }
    }
    let _ = rustls::crypto::ring::default_provider().install_default();
    if !cfg!(feature = "context-review") {
        trailer::sweep_cache();
        std::thread::spawn(trailer::sweep_ytdlp_extractions);
        std::thread::spawn(temp_prune::sweep_temp);
    }

    let proxy_state = tauri::async_runtime::block_on(stream_proxy::ProxyState::start())
        .unwrap_or_else(|e| {
            eprintln!("[stream-proxy] failed to start: {}", e);
            stream_proxy::ProxyState::placeholder()
        });
    let mpv_state = mpv::MpvState::new();
    let pip_state = pip::PipState::new();
    let pip_window_state = pip_window::PipWindowState::default();
    let fullscreen_state = fullscreen::FullscreenState::new();
    let thumbs_state = thumbs::ThumbsState::new();
    let dvr_state = dvr::DvrState::new();
    let modal_overlay_state = modal_overlay::ModalOverlayState::new();
    #[cfg(target_os = "macos")]
    mac_native::prefer_overlay_scrollers();

    let app_builder = tauri::Builder::default();
    // Dev builds can run alongside installed Loaf and other dev instances.
    #[cfg(not(debug_assertions))]
    let app_builder = app_builder.plugin(tauri_plugin_single_instance::init(|app, args, _cwd| {
        use tauri::{Emitter, Manager};
        #[cfg(windows)]
        if windows_shell::closing::keep_for_next(&args) {
            return;
        }
        if let Some(w) = app.get_webview_window("main") {
            let _ = w.show();
            let _ = w.unminimize();
            let _ = w.set_focus();
            #[cfg(windows)]
            windows_shell::force_show_foreground(&w);
        } else {
            eprintln!("[harbor::single-instance] no main window to focus, releasing the lock");
            app.exit(0);
            return;
        }
        if cfg!(feature = "context-review") {
            return;
        }
        // On Windows the deep-link plugin has passed a link on by now; twice would open it twice.
        if let Some(url) = args
            .iter()
            .find(|a| (a.starts_with("harbor://") || a.starts_with("loaf://"))
                && !(cfg!(windows) && args.len() == 2))
        {
            let _ = app.emit("harbor:stremio-deeplink", url.clone());
        }
        if let Some(path) = media_file_from_args(&args) {
            let _ = app.emit("harbor:open-file", path);
        }
        #[cfg(windows)]
        windows_shell::jump_list::report(app, &args);
    }));
    let app_builder = app_builder
        // tauri-plugin-opener injects a page script that itself opens target="_blank" anchors, duplicating Loaf's own openUrl.
        .plugin(
            tauri_plugin_opener::Builder::new()
                .open_js_links_on_click(false)
                .build(),
        )
        .plugin(tauri_plugin_os::init())
        .plugin(tauri_plugin_shell::init())
        .plugin(tauri_plugin_http::init())
        .plugin(tauri_plugin_clipboard_manager::init())
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_fs::init())
        .plugin(tauri_plugin_deep_link::init())
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_process::init())
        .plugin({
            let builder = tauri_plugin_window_state::Builder::default()
                .with_denylist(&[
                    #[cfg(any(target_os = "macos", windows))]
                    "main",
                    "harbor-cf-solver",
                ])
                .with_state_flags(
                    tauri_plugin_window_state::StateFlags::SIZE
                        | tauri_plugin_window_state::StateFlags::POSITION
                        | tauri_plugin_window_state::StateFlags::MAXIMIZED,
                );
            builder.build()
        })
        .manage(proxy_state)
        .manage(mpv_state)
        .manage(pip_state)
        .manage(pip_window_state)
        .manage(fullscreen_state)
        .manage(thumbs_state)
        .manage(dvr_state)
        .manage(modal_overlay_state)
        .manage(discord_rp::DiscordState::new())
        .manage(download::DownloadState::new());

    let app_builder = if cfg!(feature = "context-review") {
        app_builder.plugin(context_review::plugin())
    } else {
        app_builder.plugin(tauri_plugin_updater::Builder::new().build())
    };

    // Tauri keeps the first `Env` it is given.
    #[cfg(windows)]
    let app_builder = app_builder
        .plugin(windows_shell::webview::own_keys())
        .manage(app_update::no_launch_arguments());

    #[cfg(target_os = "macos")]
    let app_builder = app_builder.register_uri_scheme_protocol("stremio", |ctx, request| {
        use tauri::Emitter;
        let url = request.uri().to_string();
        let _ = ctx.app_handle().emit("harbor:stremio-deeplink", url);
        tauri::http::Response::builder()
            .status(200)
            .header("content-type", "text/html; charset=utf-8")
            .body(b"<!doctype html><meta charset=\"utf-8\"><title>Loaf</title>".to_vec())
            .unwrap()
    });

    app_builder
        .on_page_load(|webview, payload| {
            if webview.label() == "main"
                && matches!(payload.event(), tauri::webview::PageLoadEvent::Finished)
            {
                let _ = webview.window().show();
                #[cfg(all(windows, feature = "smoke"))]
                smoke::start(tauri::Manager::app_handle(webview));
            }
        })
        .setup(move |app| {
            if let Err(error) = crash_report::initialize(app.handle()) {
                eprintln!("[harbor::crash-report] initialization failed: {error}");
            }
            thumb_cache::allow_asset_access(app.handle());
            proc_guard::init();
            if !cfg!(feature = "context-review") {
                proc_guard::reap_orphans();
            }
            {
                let handle = app.handle().clone();
                tauri::async_runtime::spawn(async move {
                    crate::ytdlp_update::warm(&handle).await;
                });
            }
            if cfg!(windows) && !cfg!(feature = "context-review") {
                tauri::async_runtime::spawn(mpv::warm_probe());
            }
            #[cfg(windows)]
            {
                windows_shell::install(app.handle());
                windows_shell::links::settle();
                window_placement::install(app.handle());
                media_controls_win::init(app.handle());
            }
            #[cfg(not(windows))]
            display_fit::install(app.handle());
            install_reveal_failsafe(app.handle());
            #[cfg(not(windows))]
            ensure_window_on_screen(&app.handle());
            #[cfg(target_os = "macos")]
            {
                use tauri::Manager;
                if let Some(window) = app.handle().get_webview_window("main") {
                    if let Ok(ns_window) = window.ns_window() {
                        let ns_window_ptr = ns_window as i64;
                        if let Err(e) = mpv_render_mac::install_window_backing(ns_window_ptr) {
                            eprintln!("[harbor::mac] window backing failed: {}", e);
                        }
                        mac_native::install(app.handle(), ns_window);
                    }
                }
            }
            cast_server::ensure_started_on_setup(&app.handle());
            torrent_engine::ensure_started_on_setup(&app.handle());
            {
                let handle = app.handle().clone();
                std::thread::spawn(move || {
                    use tauri::Manager;
                    if let Ok(base) = handle.path().app_cache_dir() {
                        let _ = temp_prune::sweep_mpv_cache(base.join("mpv-cache"));
                    }
                });
            }
            {
                let handle = app.handle().clone();
                std::thread::spawn(move || discord_rp::run_loop(handle));
            }
            gamepad::spawn(app.handle().clone());
            #[cfg(desktop)]
            if let Err(e) = tray::build(&app.handle()) {
                eprintln!("[harbor::tray] build failed: {:?}", e);
            }
            Ok(())
        })
        .on_window_event(|window, event| {
            use tauri::Manager;

            if window.label() != "main" {
                return;
            }
            match event {
                #[cfg(target_os = "macos")]
                tauri::WindowEvent::CloseRequested { api, .. } => {
                    api.prevent_close();
                    mac_native::window_close::put_away(window);
                }
                #[cfg(windows)]
                tauri::WindowEvent::CloseRequested { api, .. } => {
                    api.prevent_close();
                    windows_shell::closing::requested(window);
                }
                tauri::WindowEvent::Focused(focused) => {
                    use tauri::Emitter;
                    gamepad::set_window_focused(*focused);
                    if *focused
                        && (pip::window_pip_is_active(window.app_handle())
                            || tray::always_on_top_pref())
                    {
                        let _ = window.set_always_on_top(true);
                    }
                    let minimized = if *focused {
                        false
                    } else {
                        window.is_minimized().unwrap_or(false)
                            || !window.is_visible().unwrap_or(true)
                    };
                    let _ = window.emit(
                        "harbor://window-activity",
                        serde_json::json!({ "focused": *focused, "minimized": minimized }),
                    );
                }
                tauri::WindowEvent::Destroyed => {
                    shutdown_services(window.app_handle());
                }
                _ => {}
            }
        })
        .invoke_handler(tauri::generate_handler![
            #[cfg(target_os = "macos")]
            mac_native::mac_native_sidebar_set,
            #[cfg(target_os = "macos")]
            mac_native::mac_native_toolbar_set,
            #[cfg(target_os = "macos")]
            mac_native::mac_native_search_set,
            #[cfg(target_os = "macos")]
            mac_native::mac_native_dock_set,
            #[cfg(target_os = "macos")]
            mac_native::mac_native_dock_save,
            #[cfg(target_os = "macos")]
            mac_native::mac_native_dock_take,
            #[cfg(target_os = "macos")]
            cursor_mac::mac_cursor_hide_until_moved,
            #[cfg(windows)]
            windows_shell::jump_list::windows_jump_list_set,
            #[cfg(windows)]
            windows_shell::jump_list::windows_jump_list_take,
            #[cfg(windows)]
            windows_shell::maximize_button::windows_maximize_button_set,
            crash_report::take_startup_crash_report,
            fonts::install_sub_font,
            fonts::remove_sub_font,
            fonts::list_sub_fonts,
            harbor_flush_done,
            harbor_page_started,
            harbor_startup_ready,
            close_aux_windows,
            desktop_notify::send_clickable_notification,
            install_features::install_features,
            native_module::native_module_call,
            power::power_inhibit,
            save_text_file,
            subsync::moviehash::compute_moviehash,
            subsync::sync_subtitle,
            subsync::analysis_control::subsync_cancel_session,
            subsync::cache_audio::subsync_prepare_cache_audio,
            subsync::embedded_reference::subsync_embedded_reference,
            subsync::scorer::subsync_score_transform,
            subsync::scorer::subsync_preflight_candidates,
            subsync::torrent_sync::torrent_sync_availability,
            subsync::torrent_sync::torrent_sync_subtitle,
            subsync::torrent_sync::torrent_score_transform,
            subsync::audio_tracks::audio_probe_tracks,
            subsync::fingerprint::compute_chromaprint,
            subsync::asr::asr_transcribe_windows,
            subsync::moonshine::moonshine_model_status,
            subsync::moonshine::moonshine_runtime_install,
            subsync::moonshine::moonshine_model_download,
            subsync::moonshine::moonshine_model_remove,
            subsync::moonshine::moonshine_transcribe_windows,
            subsync::playback_vad::subsync_playback_speech,
            subsync::drift_vad::vad_speech_window,
            subsync::asr::asr_verify,
            sub_extract::subtitle_extract,
            sub_extract::subtitle_extract_ass,
            cast_server::stop_stremio_sidecar,
            cast_server::cast_server_stop,
            web_server::web_serve_start,
            web_server::web_serve_stop,
            web_server::web_serve_status,
            web_server::remote_ws_broadcast,
            web_server::remote_ws_client_count,
            anime4k::anime4k_download,
            anime4k::anime4k_dir,
            asr_model::asr_ensure_model,
            asr_model::asr_model_path,
            asr_model::asr_model_status,
            asr_model::asr_model_download,
            asr_model::asr_model_remove,
            shaders::shader_download,
            shaders::shader_dir,
            svp::svp_status,
            svp::svp_launch,
            svp::svp_ensure_running,
            svp::svp_apply,
            settings_store::settings_read,
            settings_store::settings_write,
            settings_store::secrets_read,
            settings_store::secrets_write,
            media_server::media_server_request,
            proc_mem::harbor_process_memory,
            trailer::fetch_trailer,
            trailer::resolve_youtube_stream,
            profile_audio::resolve_profile_audio,
            temp_prune::temp_usage_bytes,
            temp_prune::temp_clear,
            temp_prune::cleanup_legacy_playback_cache,
            temp_prune::clear_playback_disk_cache,
            download::download_start,
            download::download_cancel,
            download_files::download_file_info,
            download_files::download_delete_file,
            download_files::harbor_download_dir,
            stream_proxy::proxy_register,
            streams::resolve_playback_redirect,
            stream_proxy::proxy_unregister,
            stream_proxy::proxy_gc_idle,
            cf_relay::cf_list_accounts,
            cf_relay::cf_deploy_relay,
            cf_relay::cf_delete_relay,
            cf_relay::cf_relay_status,
            mpv::mpv_probe,
            mpv::mpv_start,
            mpv::mpv_select_preloaded_tracks,
            external_player::external_player_start,
            external_player::external_player_command,
            external_player::external_player_stop,
            mpv::mpv_command,
            mpv::mpv_set_property,
            mpv::mpv_get_property,
            mpv::mpv_get_seekable_ranges,
            mpv::mpv_get_property_list,
            mpv::mpv_vo_passes,
            mpv::mpv_audio_devices,
            mpv::mpv_set_geometry,
            mpv::mpv_force_below,
            mpv::mpv_export_log,
            mpv::mpv_log_since,
            mpv::mpv_on_pip_changed,
            mpv::mpv_screenshot_data_url,
            mpv::mpv_save_screenshot,
            mpv::mpv_gif_start,
            mpv::mpv_gif_stop,
            mpv::mpv_gif_abort,
            mpv::mpv_clip_save,
            app_update::app_update_check,
            app_update::app_update_relaunch,
            captions::captions_open,
            captions::captions_close,
            captions::captions_push,
            captions::captions_window_is_open,
            captions::captions_request_state,
            modal_overlay::modal_overlay_open,
            modal_overlay::modal_overlay_close,
            modal_overlay::modal_overlay_emit_result,
            modal_overlay::modal_overlay_emit_state,
            modal_overlay::modal_overlay_emit_action,
            modal_overlay::modal_overlay_sync,
            modal_overlay::modal_overlay_get_pending,
            mpv::mpv_sub_add,
            mpv::mpv_sub_remove,
            mpv::sub_download,
            mpv::mpv_stop,
            mpv::mpv_restore_media_surface,
            pip::pip_open,
            pip::pip_get_session,
            pip::pip_close,
            pip::pip_publish_state,
            pip::window_pip_enter,
            pip::window_pip_exit,
            pip_window::pip_window_enter,
            pip_window::pip_window_exit,
            pip_window::pip_window_restore,
            pip_window::pip_window_fit,
            pip_window::pip_window_active,
            fullscreen::window_fullscreen_enter,
            fullscreen::window_fullscreen_exit,
            browser::browser_open,
            browser::browser_close,
            thumbs::thumbs_set_url,
            thumbs::thumbs_spawn_eager,
            thumbs::thumbs_get,
            thumbs::thumbs_prefetch,
            thumbs::thumbs_stop,
            dvr::dvr_start,
            dvr::dvr_stop,
            dvr::dvr_list,
            dvr::dvr_default_dir,
            dvr::dvr_reveal,
            usage::usage_take,
            storage::storage_sizes,
            storage::usage_read,
            storage::usage_write,
            http_fetch::harbor_fetch,
            http_fetch::clear_thumb_cache,
            http_fetch::thumb_cache_size,
            http_fetch::cached_thumb_path,
            subtitle_credentials::subtitle_credential_bind,
            subtitle_credentials::subtitle_credentials_clear,
            discord_rp::discord_set_presence,
            discord_rp::discord_clear,
            media_controls::media_controls_update,
            media_controls::media_controls_seeked,
            media_controls::media_controls_clear,
            gamepad::gamepad_list,
            gamepad::gamepad_set_enabled,
            gamepad::gamepad_set_background_input,
            discord_rp::discord_set_enabled,
            cast::cast_discover,
            harbor_lan::harbor_lan_identity,
            harbor_lan::harbor_lan_advertise,
            harbor_lan::harbor_lan_stop_advertise,
            harbor_lan::harbor_lan_discover,
            dlna::lan_ip,
            cast::cast_load,
            cast::cast_play,
            cast::cast_pause,
            cast::cast_seek,
            cast::cast_stop,
            cast::cast_status,
            cast_server::cast_server_status,
            cast_server::cast_server_restart,
            torrent_engine::torrent_engine_status,
            torrent_engine::torrent_engine_set_enabled,
            torrent_engine::torrent_engine_add,
            torrent_engine::torrent_engine_select,
            torrent_engine::torrent_engine_select_set,
            torrent_engine::torrent_engine_stats,
            torrent_engine::torrent_engine_traffic,
            torrent_engine::torrent_engine_list,
            torrent_engine::torrent_engine_pause,
            torrent_engine::torrent_engine_resume,
            torrent_engine::torrent_engine_remove,
            torrent_engine::torrent_engine_selftest,
            torrent_engine::torrent_engine_restart,
            torrent_engine::torrent_engine_hard_reset,
            torrent_engine::torrent_engine_set_options,
            transcode::cast_ffmpeg_present,
            streams::streams_run_pipeline,
            streams::streams_parse,
            streams::streams_core_version,
            local_lib::harbor_scan_folder,
            tray::tray_set_prefs,
            tray::tray_set_custom_themes,
            stremio_auth::stremio_auth_start,
            app_icon::set_app_icon,
            #[cfg(not(windows))]
            deeplink_set_stremio,
            #[cfg(not(windows))]
            deeplink_is_stremio_registered,
            #[cfg(windows)]
            windows_shell::links::deeplink_set_stremio,
            #[cfg(windows)]
            windows_shell::links::deeplink_is_stremio_registered,
            #[cfg(windows)]
            windows_shell::links::deeplink_set_harbor,
            #[cfg(windows)]
            windows_shell::links::deeplink_is_harbor_registered,
            harbor_take_pending_file,
        ])
        .build(context)
        .expect("error while building tauri application")
        .run(|app_handle, event| {
            // A click on the Dock icon while the main window is put away.
            #[cfg(target_os = "macos")]
            if let tauri::RunEvent::Reopen {
                has_visible_windows: false,
                ..
            } = event
            {
                mac_native::window_close::bring_back(app_handle);
            }
            if matches!(event, tauri::RunEvent::Exit) {
                shutdown_services(app_handle);
                #[cfg(windows)]
                windows_shell::closing::open_again();
            }
        });
}
