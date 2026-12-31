use std::collections::HashMap;
use std::ffi::CString;
use std::path::PathBuf;
use std::sync::Arc;
use std::time::Duration;

use libmpv2::events::{Event, EventContext, PropertyData};
use libmpv2::mpv_node::MpvNode;
use libmpv2::{Format, Mpv, MpvInitializer};

pub(crate) fn mpv_argv_command(mpv: &Mpv, argv: &[&str]) -> Result<(), String> {
    let cstrings: Vec<CString> = argv
        .iter()
        .map(|s| CString::new(*s).map_err(|e| format!("cstring: {}", e)))
        .collect::<Result<Vec<_>, _>>()?;
    let mut ptrs: Vec<*const std::os::raw::c_char> = cstrings.iter().map(|c| c.as_ptr()).collect();
    ptrs.push(std::ptr::null());
    let rc = unsafe { libmpv2_sys::mpv_command(mpv.ctx.as_ptr(), ptrs.as_mut_ptr()) };
    if rc < 0 {
        return Err(format!("mpv_command rc={}", rc));
    }
    Ok(())
}
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use tauri::Manager;
use tauri::{AppHandle, Emitter, State};
use tokio::sync::Mutex;
use uuid::Uuid;

#[cfg(test)]
use crate::mpv_http::mpv_header_field;
pub(crate) use crate::mpv_http::stream_http_options;

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct MpvProbe {
    pub available: bool,
    pub binary: Option<String>,
    pub version: Option<String>,
    pub error: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MpvStartArgs {
    pub url: String,
    pub start_at_sec: Option<f64>,
    pub subtitles: Option<Vec<MpvSub>>,
    pub anime4k: Option<bool>,
    pub hdr_to_sdr: Option<bool>,
    pub embed: Option<bool>,
    pub anime4k_shaders: Option<Vec<String>>,
    pub mac_edr: Option<bool>,
    pub is_live: Option<bool>,
    pub startup_profile: Option<String>,
    /// Opt-in: buffer network streams to disk instead of RAM.
    pub disk_cache: Option<bool>,
    pub disk_cache_dir: Option<String>,
    pub disk_cache_max_bytes: Option<u64>,
    pub headers: Option<HashMap<String, String>>,
    pub extra_options: Option<String>,
    pub renderer: Option<String>,
    pub force_yuv420p: Option<bool>,
}

#[derive(Debug, Clone, Copy, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct MpvGeometry {
    pub css_left: f64,
    pub css_top: f64,
    pub css_width: f64,
    pub css_height: f64,
    pub css_view_w: f64,
    pub css_view_h: f64,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub(crate) struct NativeMpvRect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

pub(crate) fn map_css_geometry(
    css: &MpvGeometry,
    native_width: f64,
    native_height: f64,
) -> NativeMpvRect {
    let full_surface = NativeMpvRect {
        x: 0.0,
        y: 0.0,
        width: native_width,
        height: native_height,
    };
    if !css.css_left.is_finite()
        || !css.css_top.is_finite()
        || !css.css_width.is_finite()
        || !css.css_height.is_finite()
        || !css.css_view_w.is_finite()
        || !css.css_view_h.is_finite()
        || css.css_width <= 0.0
        || css.css_height <= 0.0
        || css.css_view_w <= 0.0
        || css.css_view_h <= 0.0
    {
        return full_surface;
    }

    let scale_x = native_width / css.css_view_w;
    let scale_y = native_height / css.css_view_h;
    let mut x = css.css_left * scale_x;
    let mut y = css.css_top * scale_y;
    let mut width = css.css_width * scale_x;
    let mut height = css.css_height * scale_y;

    if css.css_left.abs() <= 2.0 {
        width += x;
        x = 0.0;
    }
    if css.css_top.abs() <= 2.0 {
        height += y;
        y = 0.0;
    }
    if css.css_left + css.css_width >= css.css_view_w - 2.0 {
        width = native_width - x;
    }
    if css.css_top + css.css_height >= css.css_view_h - 2.0 {
        height = native_height - y;
    }

    x = x.clamp(0.0, (native_width - 1.0).max(0.0));
    y = y.clamp(0.0, (native_height - 1.0).max(0.0));
    width = width.clamp(1.0, (native_width - x).max(1.0));
    height = height.clamp(1.0, (native_height - y).max(1.0));

    NativeMpvRect {
        x,
        y,
        width,
        height,
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MpvSub {
    pub url: String,
    pub lang: Option<String>,
}

pub struct MpvState {
    inner: Arc<Mutex<Option<MpvSession>>>,
}

struct MpvSession {
    preload: Arc<crate::mpv_preload::PreloadSelection>,
    mpv: Arc<Mpv>,
    is_live: bool,
    #[cfg(windows)]
    embedded: bool,
}

impl MpvState {
    pub fn new() -> Self {
        Self {
            inner: Arc::new(Mutex::new(None)),
        }
    }

    #[cfg(windows)]
    async fn embedded(&self) -> bool {
        let session = self.inner.lock().await;
        session.as_ref().is_some_and(|session| session.embedded)
    }

    /// The live handle, so the render target can be moved to another window without
    /// restarting playback. A second session would re-open the stream and seek.
    #[cfg(target_os = "macos")]
    pub(crate) async fn ctx_addr(&self) -> Option<usize> {
        let guard = self.inner.lock().await;
        guard
            .as_ref()
            .map(|session| session.mpv.ctx.as_ptr() as usize)
    }

    pub(crate) async fn active_file_path(&self) -> Result<Option<String>, String> {
        let session = self.inner.lock().await;
        let Some(session) = session.as_ref() else {
            return Ok(None);
        };
        let path = match session.mpv.get_property::<String>("path") {
            Ok(path) => path,
            // An idle mpv instance has no path, but can outlive the last loaded file.
            // Only allow deletion when mpv positively confirms that no file is loaded.
            Err(_) if matches!(session.mpv.get_property::<bool>("idle-active"), Ok(true)) => {
                return Ok(None);
            }
            Err(_) => return Err("Could not verify the file currently in playback.".into()),
        };
        if let Ok(url) = url::Url::parse(&path) {
            if url.scheme() == "file" {
                return Ok(url
                    .to_file_path()
                    .ok()
                    .map(|path| path.to_string_lossy().into_owned()));
            }
            if !std::path::Path::new(&path).is_absolute() {
                return Ok(None);
            }
        }
        Ok(Some(path))
    }
}

#[cfg(target_os = "macos")]
static MAC_EDR_ACTIVE: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);

#[cfg(target_os = "macos")]
pub(crate) fn mac_edr_active() -> bool {
    MAC_EDR_ACTIVE.load(std::sync::atomic::Ordering::Relaxed)
}

const OBSERVED_PROPS: &[(&str, u64, PropertyKind)] = &[
    ("time-pos", 1, PropertyKind::Double),
    ("duration", 2, PropertyKind::Double),
    ("pause", 3, PropertyKind::Flag),
    ("eof-reached", 4, PropertyKind::Flag),
    ("track-list", 5, PropertyKind::Node),
    ("volume", 6, PropertyKind::Double),
    ("mute", 7, PropertyKind::Flag),
    ("chapter-list", 8, PropertyKind::Node),
    ("sub-delay", 9, PropertyKind::Double),
    ("audio-delay", 10, PropertyKind::Double),
    ("sub-text", 11, PropertyKind::String),
    ("sub-start", 12, PropertyKind::Double),
    ("af", 13, PropertyKind::String),
    ("dwidth", 14, PropertyKind::Int64),
    ("dheight", 15, PropertyKind::Int64),
    ("video-params/gamma", 16, PropertyKind::String),
    ("demuxer-cache-duration", 17, PropertyKind::Double),
    ("paused-for-cache", 18, PropertyKind::Flag),
    ("secondary-sub-text", 19, PropertyKind::String),
    ("path", 20, PropertyKind::String),
    ("audio-device-list", 21, PropertyKind::Node),
    // Native decoded size. `dwidth`/`dheight` are the post-scale display size,
    // so upscaler presets need these to know how much headroom the window has.
    ("width", 22, PropertyKind::Int64),
    ("height", 23, PropertyKind::Int64),
    ("sub-fps", 24, PropertyKind::Double),
];

#[derive(Clone, Copy)]
enum PropertyKind {
    Double,
    Flag,
    Int64,
    String,
    Node,
}

impl PropertyKind {
    fn fmt(&self) -> Format {
        match self {
            PropertyKind::Double => Format::Double,
            PropertyKind::Flag => Format::Flag,
            PropertyKind::Int64 => Format::Int64,
            PropertyKind::String => Format::String,
            PropertyKind::Node => Format::Node,
        }
    }
}

#[cfg(unix)]
fn force_c_numeric_locale() {
    unsafe {
        libc::setlocale(libc::LC_NUMERIC, b"C\0".as_ptr() as *const libc::c_char);
    }
}

#[cfg(not(unix))]
fn force_c_numeric_locale() {}

/// Only a success is kept: a failed test is made again when next asked.
static PROBE: tokio::sync::OnceCell<MpvProbe> = tokio::sync::OnceCell::const_new();
/// Long enough after launch that the test is not in the way of the first screen.
const PROBE_AFTER: Duration = Duration::from_secs(4);

#[tauri::command]
pub async fn mpv_probe(_app: AppHandle) -> MpvProbe {
    probe_once().await
}

/// Tests mpv ahead of the first Play, which would otherwise wait for it.
pub(crate) async fn warm_probe() {
    tokio::time::sleep(PROBE_AFTER).await;
    probe_once().await;
}

/// One test at a time: a Play that comes while one runs waits for its answer.
async fn probe_once() -> MpvProbe {
    let tried = PROBE
        .get_or_try_init(|| async {
            let probe = tokio::task::spawn_blocking(run_probe)
                .await
                .unwrap_or_else(|error| failed_probe(format!("libmpv test failed: {error}")));
            if probe.available {
                Ok(probe)
            } else {
                Err(probe)
            }
        })
        .await;
    match tried {
        Ok(probe) => probe.clone(),
        Err(probe) => probe,
    }
}

fn failed_probe(error: String) -> MpvProbe {
    MpvProbe {
        available: false,
        binary: None,
        version: None,
        error: Some(error),
    }
}

fn run_probe() -> MpvProbe {
    force_c_numeric_locale();
    match Mpv::with_initializer(|init| {
        let _ = init.set_property("media-controls", "no");
        Ok(())
    }) {
        Ok(mpv) => {
            let version = mpv
                .get_property::<String>("mpv-version")
                .ok()
                .or_else(|| Some("libmpv (embedded)".to_string()));
            MpvProbe {
                available: true,
                binary: Some("embedded libmpv".into()),
                version,
                error: None,
            }
        }
        Err(e) => failed_probe(format!("libmpv init failed: {}", e)),
    }
}

#[derive(Debug, Serialize, Deserialize)]
pub struct AudioDevice {
    pub name: String,
    pub description: String,
}

fn read_audio_devices(mpv: &Mpv) -> Vec<AudioDevice> {
    let node = match mpv.get_property::<MpvNode>("audio-device-list") {
        Ok(n) => n,
        Err(_) => return Vec::new(),
    };
    let mut out = Vec::new();
    if let Some(arr) = node.array() {
        for item in arr {
            let mut name = String::new();
            let mut description = String::new();
            if let Some(map) = item.map() {
                for (k, v) in map {
                    match k.as_str() {
                        "name" => name = v.str().unwrap_or_default().to_string(),
                        "description" => description = v.str().unwrap_or_default().to_string(),
                        _ => {}
                    }
                }
            }
            if !name.is_empty() && name != "auto" {
                out.push(AudioDevice { name, description });
            }
        }
    }
    out
}

#[tauri::command]
pub async fn mpv_audio_devices(state: State<'_, MpvState>) -> Result<Vec<AudioDevice>, String> {
    let existing = {
        let g = state.inner.lock().await;
        g.as_ref().map(|s| s.mpv.clone())
    };
    if let Some(mpv) = existing {
        return Ok(read_audio_devices(&mpv));
    }
    force_c_numeric_locale();
    let mpv = Mpv::with_initializer(|init| {
        let _ = init.set_property("media-controls", "no");
        Ok(())
    })
    .map_err(|e| format!("mpv init: {}", e))?;
    Ok(read_audio_devices(&mpv))
}

// Selecting a removed USB/Bluetooth/WASAPI endpoint can make mpv disable audio
// entirely while video keeps playing. Check the effective option (including any
// advanced mpv.conf override) against mpv's own enumeration before loadfile.
// An empty list can also mean the backend cannot enumerate, so never replace a
// preferred output without positive evidence that it is missing.
#[cfg(any(windows, test))]
fn audio_device_unavailable(selected: &str, devices: &[AudioDevice]) -> bool {
    !selected.is_empty()
        && selected != "auto"
        && !devices.is_empty()
        && !devices.iter().any(|device| device.name == selected)
}

#[cfg(windows)]
fn fallback_missing_audio_device(mpv: &Mpv) {
    let Ok(selected) = mpv.get_property::<String>("audio-device") else {
        return;
    };
    // Listing the devices is slow, and only a chosen one can be missing.
    if selected.is_empty() || selected == "auto" {
        return;
    }
    if !audio_device_unavailable(&selected, &read_audio_devices(mpv)) {
        return;
    }
    // The saved choice stays: the device can be used again once it is connected. Only this
    // session plays through the system's default.
    match mpv.set_property("audio-device", "auto") {
        Ok(()) => eprintln!("[harbor::mpv] chosen audio device missing; using the default"),
        Err(error) => eprintln!("[harbor::mpv] no fall back to the default audio device: {error}"),
    }
}

pub(crate) fn audio_client_name() -> &'static str {
    "Harbor"
}

fn apply_pre_init(
    init: &MpvInitializer,
    args: &MpvStartArgs,
    embed_hwnd: Option<&str>,
) -> Result<(), String> {
    // Property sets here are best-effort. Some builds of mpv (e.g. a
    // meson build without Lua) omit optional properties like `osc`. Treat
    // PROPERTY_NOT_FOUND as non-fatal so the player still initializes.
    let set = |k: &str, v: &str| {
        if let Err(e) = init.set_property(k, v) {
            eprintln!("[harbor::mpv] pre-init skip {}: {}", k, e);
        }
    };
    // Scripts and script options must be applied before mpv initializes; they
    // cannot be set afterwards. Parse them out of extra_options so the
    // post-init pass skips them.
    let (init_only_pairs, _rest) = args
        .extra_options
        .as_deref()
        .map(split_extra_option_pairs)
        .unwrap_or_default();
    let joined_init_only = join_init_only_pairs(&init_only_pairs);
    set("title", "Harbor");
    set("audio-client-name", audio_client_name());
    set("terminal", "no");
    set("log-file", "");
    set("msg-level", "all=warn,vo=v,d3d11=v,gpu=v,win32=v");
    let is_live = args.is_live.unwrap_or(false);
    set("ytdl", if is_live { "yes" } else { "no" });
    let (user_agent, header_fields) = stream_http_options(&args.headers);
    set("user-agent", &user_agent);
    if !header_fields.is_empty() {
        set("http-header-fields", &header_fields.join(","));
    }
    let on_mac_embed = cfg!(target_os = "macos") && embed_hwnd.is_some();
    #[cfg(target_os = "macos")]
    let macos_major = objc2_foundation::NSProcessInfo::processInfo()
        .operatingSystemVersion()
        .majorVersion;
    #[cfg(target_os = "macos")]
    if macos_major == 27 {
        // macOS 27 can reject planar CoreAudio formats, forcing mpv to fall back
        // to AVFoundation, which can stall when playback speed changes.
        set("audio-format", "float");
    }
    if on_mac_embed {
        set("hwdec", "videotoolbox-copy");
        set("force-window", "no");
    } else {
        set("hwdec", "auto-safe");
        set("force-window", "immediate");
    }
    if args.embed.unwrap_or(false) && cfg!(target_os = "macos") {
        // libmpv normally wakes the render callback ahead of the target
        // presentation time and blocks inside render() until that time. Both
        // platform render APIs run on the application UI thread, so that wait
        // also stalls the WebKit overlay. Wake at the target time instead.
        set("video-timing-offset", "0");
    }
    set("input-default-bindings", "no");
    set("input-media-keys", "no");
    set("input-cursor", "no");
    // `osc` is provided by mpv's optional on-screen-controller script. Some
    // libmpv builds do not ship that script, so its option is
    // unavailable. Harbor supplies its own controls either way.
    let _ = set("osc", "no");
    set("osd-level", "0");
    set("cursor-autohide", "200");
    set("volume-max", "600");
    set("sub-codepage", "utf-8");
    let _ = init.set_property("background-color", "#000000");
    let _ = init.set_property("background", "color");
    let _ = init.set_property("media-controls", "no");

    #[cfg(windows)]
    if let Some(hwnd) = embed_hwnd {
        let wid: i64 = hwnd
            .parse()
            .map_err(|e| format!("parse wid {hwnd}: {e}"))?;
        init.set_property("wid", wid)
            .map_err(|e| format!("set wid={wid}: {e}"))?;
        set("gpu-api", "d3d11");
    }
    if embed_hwnd.is_none() && !args.embed.unwrap_or(false) {
        set("ontop", "yes");
        set("border", "no");
    }

    // A silently dropped option looks identical to a working one from the
    // outside, so shader failures in particular need to reach the log rather
    // than vanish into a discarded Result.
    let opt = |k: &str, v: &str| {
        if let Err(e) = init.set_property(k, v) {
            eprintln!("[harbor::mpv] pre-init option {k} rejected: {e}");
        }
    };
    // Windows shows HDR films in the desktop's ordinary colours; there is no setting for it.
    if cfg!(windows) || args.hdr_to_sdr.unwrap_or(false) {
        opt("tone-mapping", "spline");
        opt("gamut-mapping-mode", "perceptual");
        opt("hdr-compute-peak", "yes");
        opt("hdr-contrast-recovery", "0.30");
        opt("hdr-peak-percentile", "99.995");
        opt("dither-depth", "auto");
        opt("target-trc", "bt.1886");
        opt("target-prim", "bt.709");
        opt("target-colorspace-hint", "yes");
    } else {
        #[cfg(target_os = "macos")]
        {
            opt("target-colorspace-hint", "yes");
        }
    }

    if let Some(shaders) = &args.anime4k_shaders {
        let cleaned: Vec<String> = shaders
            .iter()
            .filter(|s| !s.is_empty())
            .map(|s| s.replace('\\', "/"))
            .collect();
        if !cleaned.is_empty() {
            let joined = cleaned.join(PATH_LIST_SEPARATOR);
            opt("glsl-shaders", &joined);
        }
    }

    if let Some(start) = args.start_at_sec {
        if start > 0.0 {
            set("start", &format!("{}", start));
        }
    }
    for (key, value) in &joined_init_only {
        set(key, value);
    }
    Ok(())
}

/// mpv splits its path list options as the system splits PATH.
const PATH_LIST_SEPARATOR: &str = if cfg!(windows) { ";" } else { ":" };

fn parse_extra_option_lines(raw: &str) -> Vec<(String, String)> {
    let mut options = Vec::new();
    for line in raw.lines() {
        let line = line.trim();
        if line.is_empty() || line.starts_with('#') || line.starts_with("//") {
            continue;
        }
        let (key, value) = if let Some((k, v)) = line.split_once('=') {
            (k.trim(), v.trim())
        } else if let Some((k, v)) = line.split_once(char::is_whitespace) {
            (k.trim(), v.trim())
        } else {
            (line, "yes")
        };
        let key = key.trim_start_matches("--").trim();
        if key.is_empty()
            || key.eq_ignore_ascii_case("log-file")
            || key.eq_ignore_ascii_case("terminal")
        {
            continue;
        }
        options.push((key.to_string(), value.to_string()));
    }
    options
}

/// Extra-option keys that only take effect before mpv initializes. Scripts
/// and script options must be present when mpv_initialize runs; setting them
/// afterwards is rejected or silently ignored.
const EXTRA_INIT_ONLY_KEYS: &[&str] = &["scripts", "script-opts", "load-scripts", "load-script"];

fn is_init_only_key(key: &str) -> bool {
    EXTRA_INIT_ONLY_KEYS
        .iter()
        .any(|k| k.eq_ignore_ascii_case(key))
}

/// Splits parsed extra options into (init_only, rest), preserving the order
/// within each bucket. `load-script` entries are folded into the `scripts`
/// bucket so every script path is joined and applied together pre-init.
fn split_extra_option_pairs(raw: &str) -> (Vec<(String, String)>, Vec<(String, String)>) {
    let mut init_only = Vec::new();
    let mut rest = Vec::new();
    for (key, value) in parse_extra_option_lines(raw) {
        if is_init_only_key(&key) {
            let key = key.to_ascii_lowercase();
            let key = if key == "load-script" {
                "scripts".to_string()
            } else {
                key
            };
            init_only.push((key, value));
        } else {
            rest.push((key, value));
        }
    }
    (init_only, rest)
}

/// Joins init-only pairs into single option values. `scripts` entries are
/// joined with ';' on Windows and ':' elsewhere (empty entries rejected),
/// `script-opts` with ',', and `load-scripts` keeps the last non-empty value.
fn join_init_only_pairs(pairs: &[(String, String)]) -> Vec<(String, String)> {
    let mut scripts: Vec<String> = Vec::new();
    let mut script_opts: Vec<String> = Vec::new();
    let mut load_scripts: Option<String> = None;
    for (key, value) in pairs {
        match key.as_str() {
            "scripts" => {
                if !value.is_empty() {
                    scripts.push(value.clone());
                }
            }
            "script-opts" => {
                if !value.is_empty() {
                    script_opts.push(value.clone());
                }
            }
            "load-scripts" => {
                if !value.is_empty() {
                    load_scripts = Some(value.clone());
                }
            }
            _ => {}
        }
    }
    let mut out = Vec::new();
    if !scripts.is_empty() {
        out.push(("scripts".to_string(), scripts.join(PATH_LIST_SEPARATOR)));
    }
    if !script_opts.is_empty() {
        out.push(("script-opts".to_string(), script_opts.join(",")));
    }
    if let Some(v) = load_scripts {
        out.push(("load-scripts".to_string(), v));
    }
    out
}

fn is_disk_cache_option(key: &str) -> bool {
    matches!(
        key.to_ascii_lowercase().as_str(),
        "cache-on-disk" | "cache-dir" | "demuxer-cache-dir"
    )
}

const DISK_CACHE_DEFAULT_BYTES: u64 = 5 * 1024 * 1024 * 1024;
const DISK_CACHE_MIN_BYTES: u64 = 512 * 1024 * 1024;
const DISK_CACHE_MAX_BYTES: u64 = 100 * 1024 * 1024 * 1024;

#[derive(Debug, Clone, PartialEq)]
struct DiskCachePlan {
    dir: std::path::PathBuf,
    max_bytes: u64,
}

fn disk_cache_plan(
    args: &MpvStartArgs,
    default_base: &std::path::Path,
) -> Result<Option<DiskCachePlan>, String> {
    if args.disk_cache != Some(true) || args.is_live == Some(true) {
        return Ok(None);
    }
    let dir = crate::temp_prune::playback_cache_dir(default_base, args.disk_cache_dir.as_deref())?;
    let max_bytes = args
        .disk_cache_max_bytes
        .unwrap_or(DISK_CACHE_DEFAULT_BYTES)
        .clamp(DISK_CACHE_MIN_BYTES, DISK_CACHE_MAX_BYTES);
    Ok(Some(DiskCachePlan { dir, max_bytes }))
}

// mpv deletes its cache file when playback closes; the sweeps before each start and on exit catch crash leftovers.
fn disk_cache_properties(plan: Option<&DiskCachePlan>) -> Vec<(&'static str, String)> {
    let Some(plan) = plan else {
        return vec![("cache-on-disk", "no".to_string())];
    };
    let ahead = plan.max_bytes / 4 * 3;
    vec![
        ("demuxer-cache-dir", plan.dir.to_string_lossy().into_owned()),
        ("cache-on-disk", "yes".to_string()),
        ("demuxer-max-bytes", ahead.to_string()),
        (
            "demuxer-max-back-bytes",
            (plan.max_bytes - ahead).to_string(),
        ),
        ("demuxer-readahead-secs", "1800".to_string()),
        ("cache-secs", "1800".to_string()),
    ]
}

fn apply_disk_cache(mpv: &Mpv, plan: Option<&DiskCachePlan>) {
    for (key, value) in disk_cache_properties(plan) {
        let result = if key == "demuxer-cache-dir" {
            // mpv before 0.41 names the folder option cache-dir.
            mpv.set_property(key, value.as_str())
                .or_else(|_| mpv.set_property("cache-dir", value.as_str()))
        } else {
            mpv.set_property(key, value.as_str())
        };
        if let Err(error) = result {
            eprintln!("[harbor::mpv] disk cache {key} rejected: {error:?}");
            if key == "demuxer-cache-dir" {
                let _ = mpv.set_property("cache-on-disk", "no");
                return;
            }
        }
    }
}

fn apply_extra_mpv_options(mpv: &Mpv, raw: &str) {
    for (key, value) in parse_extra_option_lines(raw) {
        if is_init_only_key(&key) {
            eprintln!("[harbor::mpv] extra option {} skipped (init-only)", key);
            continue;
        }
        if is_disk_cache_option(&key) {
            eprintln!(
                "[harbor::mpv] extra option {} skipped (disk caching is disabled)",
                key
            );
            continue;
        }
        match mpv.set_property(&key, value.as_str()) {
            Ok(()) => eprintln!("[harbor::mpv] extra option set {}", key),
            Err(e) => eprintln!("[harbor::mpv] extra option {} rejected: {:?}", key, e),
        }
    }
}

fn is_local_network_url(url: &str) -> bool {
    let rest = match url.split_once("://") {
        Some((_, r)) => r,
        None => return false,
    };
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    let host = match authority.rsplit_once(':') {
        Some((h, p)) if !p.is_empty() && p.chars().all(|c| c.is_ascii_digit()) => h,
        _ => authority,
    };
    let host = host.trim_start_matches('[').trim_end_matches(']');
    if host.eq_ignore_ascii_case("localhost") || host == "::1" {
        return true;
    }
    if host.starts_with("127.") || host.starts_with("10.") || host.starts_with("192.168.") {
        return true;
    }
    match host.strip_prefix("172.").and_then(|r| r.split_once('.')) {
        Some((second, _)) => matches!(second.parse::<u8>(), Ok(n) if (16..=31).contains(&n)),
        None => false,
    }
}

fn network_timeout_for(url: &str) -> &'static str {
    if is_local_network_url(url) {
        "600"
    } else {
        // How long a silent connection is waited on before reconnecting.
        "20"
    }
}

fn source_kind(url: &str) -> &'static str {
    if is_local_network_url(url) {
        "local-http"
    } else if url.starts_with("https://") {
        "https"
    } else if url.starts_with("http://") {
        "http"
    } else if url.starts_with("file://") || !url.contains("://") {
        "local-file"
    } else {
        "other"
    }
}

#[tauri::command]
pub async fn mpv_start(
    app: AppHandle,
    state: State<'_, MpvState>,
    args: MpvStartArgs,
) -> Result<(), String> {
    let want_embed = args.embed.unwrap_or(false);
    let mut g = state.inner.lock().await;
    let prev = g.take();
    if let Some(prev) = prev {
        #[cfg(target_os = "macos")]
        {
            let (tx, rx) = std::sync::mpsc::sync_channel::<()>(1);
            let _ = app.run_on_main_thread(move || {
                let _ = crate::mpv_render_mac::uninstall();
                let _ = prev.mpv.command("quit", &[]);
                drop(prev);
                let _ = tx.send(());
            });
            let _ = rx.recv_timeout(std::time::Duration::from_millis(4000));
        }
        #[cfg(windows)]
        end_session(&app, prev).await;
    }

    let embed_hwnd = if want_embed {
        get_main_hwnd_str(&app)
    } else {
        None
    };
    eprintln!(
        "[harbor::mpv] start source_kind={} want_embed={} embed_hwnd={:?}",
        source_kind(&args.url),
        want_embed,
        embed_hwnd
    );
    let disk_cache = match app.path().app_cache_dir() {
        Ok(base) => disk_cache_plan(&args, &base),
        Err(error) => Err(error.to_string()),
    }
    .and_then(|plan| match plan {
        Some(plan) => {
            crate::temp_prune::prepare_playback_cache_dir(&plan.dir)?;
            crate::temp_prune::sweep_mpv_cache(plan.dir.clone());
            crate::temp_prune::remember_playback_cache_dir(&plan.dir);
            Ok(Some(plan))
        }
        None => Ok(None),
    })
    .unwrap_or_else(|error| {
        eprintln!("[harbor::mpv] disk cache unavailable, buffering in RAM: {error}");
        None
    });
    let embed_hwnd_for_init = embed_hwnd.clone();
    let args_for_init = args.clone();
    let init_err: Arc<std::sync::Mutex<Option<String>>> = Arc::new(std::sync::Mutex::new(None));
    let init_err_cap = init_err.clone();

    force_c_numeric_locale();
    let mpv = Mpv::with_initializer(move |init| {
        if let Err(e) = apply_pre_init(
            &init,
            &args_for_init,
            embed_hwnd_for_init.as_deref(),
        ) {
            eprintln!("[harbor::mpv] pre-init failed: {}", e);
            if let Ok(mut g) = init_err_cap.lock() {
                *g = Some(e);
            }
            return Err(libmpv2::Error::Raw(-1));
        }
        Ok(())
    })
    .map_err(|e| {
        let msg = if let Ok(g) = init_err.lock() {
            g.clone().unwrap_or_else(|| format!("mpv init: {}", e))
        } else {
            format!("mpv init: {}", e)
        };
        eprintln!("[harbor::mpv] init error: {}", msg);
        msg
    })?;

    // Never write the demuxer cache to disk. Debrid and HTTPS streams stay in
    // RAM (bounded by demuxer-max-bytes); mpv's disk cache is append-only and
    // would grow to the size of everything played during the session.
    let _ = mpv.set_property("cache-on-disk", "no");

    unsafe {
        let level = std::ffi::CString::new("v").unwrap();
        libmpv2_sys::mpv_request_log_messages(mpv.ctx.as_ptr(), level.as_ptr());
    }
    let use_render_api = cfg!(target_os = "macos") && want_embed;
    if !use_render_api {
        let vo = match args.renderer.as_deref() {
            Some("gpu") => "gpu",
            _ => "gpu-next",
        };
        if let Err(e) = mpv.set_property("vo", vo) {
            eprintln!("[harbor::mpv] vo set FAILED: {:?}", e);
        }
        if args.force_yuv420p.unwrap_or(false) {
            if let Err(e) = mpv.set_property("vf-append", "format=yuv420p") {
                eprintln!("[harbor::mpv] vf yuv420p rejected: {:?}", e);
            }
        }
    } else {
        if let Err(e) = mpv.set_property("vo", "libmpv") {
            eprintln!("[harbor::mpv] vo=libmpv FAILED: {:?}", e);
        }
        let _ = mpv.set_property("force-window", "no");
    }

    #[cfg(target_os = "macos")]
    if use_render_api {
        let window = app
            .get_webview_window("main")
            .ok_or_else(|| "main window missing for render API install".to_string())?;
        let ns_window_ptr = window
            .ns_window()
            .map_err(|e| format!("ns_window: {:?}", e))? as i64;
        let mpv_ctx_addr: usize = mpv.ctx.as_ptr() as usize;
        let mac_edr = args.mac_edr.unwrap_or(false);
        MAC_EDR_ACTIVE.store(mac_edr, std::sync::atomic::Ordering::Relaxed);
        let (tx, rx) = std::sync::mpsc::sync_channel::<Result<(), String>>(1);
        let _ = app.run_on_main_thread(move || {
            let res = match std::ptr::NonNull::new(mpv_ctx_addr as *mut libmpv2_sys::mpv_handle) {
                Some(p) => crate::mpv_render_mac::install(p, ns_window_ptr, mac_edr),
                None => Err("null mpv ctx".into()),
            };
            let _ = tx.send(res);
        });
        match rx.recv_timeout(std::time::Duration::from_millis(3000)) {
            Ok(Ok(())) => eprintln!("[harbor::mpv_mac] install OK"),
            Ok(Err(e)) => {
                eprintln!("[harbor::mpv_mac] install failed: {}", e);
                return Err(format!("mac render install: {}", e));
            }
            Err(e) => {
                eprintln!("[harbor::mpv_mac] install timed out: {:?}", e);
                return Err("mac render install timeout".into());
            }
        }
    }

    // mpv 0.42 fetches http(s) with libcurl, which ignores network-timeout: a
    // connection that goes quiet (a Wi-Fi change) is waited on indefinitely.
    // FFmpeg's networking honors it and the reconnect options set below.
    if let Err(e) = mpv.set_property("curl-enabled", "no") {
        eprintln!("[harbor::mpv] curl-enabled rejected: {:?}", e);
    }

    let is_live = args.is_live.unwrap_or(false);
    if is_live {
        let _ = mpv.set_property("cache", "yes");
        let _ = mpv.set_property("cache-secs", "30");
        let _ = mpv.set_property("cache-pause", "yes");
        let _ = mpv.set_property("cache-pause-initial", "no");
        let _ = mpv.set_property("demuxer-max-bytes", "64MiB");
        let _ = mpv.set_property("demuxer-max-back-bytes", "16MiB");
        let _ = mpv.set_property("demuxer-readahead-secs", "20");
        let _ = mpv.set_property("network-timeout", "60");
        let _ = mpv.set_property(
            "stream-lavf-o",
            "reconnect=1,reconnect_delay_max=5,reconnect_on_network_error=1",
        );
        let _ = mpv.set_property("demuxer-lavf-o", "http_seekable=0,http_persistent=0");
        let _ = mpv.set_property("stream-buffer-size", "16MiB");
    } else {
        let high_bitrate = args.startup_profile.as_deref() == Some("high-bitrate");
        let _ = mpv.set_property("cache", "yes");
        let _ = mpv.set_property("cache-secs", if high_bitrate { "45" } else { "30" });
        let _ = mpv.set_property("cache-pause", "yes");
        let _ = mpv.set_property("cache-pause-initial", "no");
        let _ = mpv.set_property("cache-pause-wait", if high_bitrate { "2" } else { "1" });
        let _ = mpv.set_property(
            "demuxer-max-bytes",
            if high_bitrate { "256MiB" } else { "128MiB" },
        );
        let _ = mpv.set_property(
            "demuxer-max-back-bytes",
            if high_bitrate { "64MiB" } else { "32MiB" },
        );
        let _ = mpv.set_property(
            "demuxer-readahead-secs",
            if high_bitrate { "45" } else { "30" },
        );
        let _ = mpv.set_property("network-timeout", network_timeout_for(&args.url));
        // No reconnect_streamed: on AES-128 HLS every segment ends in a normal
        // EOF that ffmpeg then retries from offset 0, gets an empty body, and
        // backs off 1/3/7s. Measured on a vixsrc stream: 7 segments and 55s of
        // backoff per 100s with the flag, 94 segments and 0s without it.
        let reconnect_opts = "reconnect=1,reconnect_on_network_error=1,reconnect_on_http_error=429,reconnect_delay_max=10,reconnect_delay_total_max=60";
        match mpv.set_property("stream-lavf-o", reconnect_opts) {
            Ok(()) => eprintln!("[harbor::mpv] stream-lavf-o set {}", reconnect_opts),
            Err(e) => eprintln!("[harbor::mpv] stream-lavf-o rejected: {:?}", e),
        }
        let _ = mpv.set_property(
            "stream-buffer-size",
            if high_bitrate { "32MiB" } else { "16MiB" },
        );
    }
    // mpv may auto-select an embedded subtitle as soon as loadfile runs. Keep
    // both subtitle slots empty until Harbor applies the user's language choice.
    // Still discover sidecars beside local files so they are available in the
    // track picker even for libraries indexed before sidecars were persisted.
    let _ = mpv.set_property("sub-auto", "all");
    let _ = mpv.set_property("sid", "no");
    let _ = mpv.set_property("secondary-sid", "no");
    if want_embed {
        let _ = mpv.set_property("sub-visibility", "no");
        let _ = mpv.set_property("secondary-sub-visibility", "no");
    }

    if let Some(fonts) = crate::fonts::sub_fonts_dir(&app) {
        if let Some(s) = fonts.to_str() {
            let _ = mpv.set_property("sub-fonts-dir", s);
        }
    }
    let _ = mpv.set_property("sub-font-provider", "auto");
    let _ = mpv.set_property("sub-font", "sans-serif");
    let _ = mpv.set_property("sub-ass-shaper", "complex");
    let _ = mpv.set_property("embeddedfonts", "yes");

    if let Some(extra) = args.extra_options.as_deref() {
        apply_extra_mpv_options(&mpv, extra);
    }
    // Advanced options cannot touch the disk cache; only the opt-in setting turns it on, after them so its cap wins.
    apply_disk_cache(&mpv, disk_cache.as_ref());
    #[cfg(windows)]
    fallback_missing_audio_device(&mpv);

    if is_live {
        for (k, v) in [
            ("scale", "bilinear"),
            ("dscale", "bilinear"),
            ("cscale", "bilinear"),
            ("dither", "no"),
            ("deband", "no"),
            ("correct-downscaling", "no"),
            ("linear-downscaling", "no"),
            ("sigmoid-upscaling", "no"),
            ("hdr-compute-peak", "no"),
            ("interpolation", "no"),
        ] {
            let _ = mpv.set_property(k, v);
        }
    }

    let mpv_arc = Arc::new(mpv);
    let preload = Arc::new(crate::mpv_preload::PreloadSelection::default());
    // on_preloaded runs after demuxing, before track selection and decoding.
    let _ =
        unsafe { libmpv2_sys::mpv_hook_add(mpv_arc.ctx.as_ptr(), 0, c"on_preloaded".as_ptr(), 0) };

    let event_ctx = EventContext::new(mpv_arc.ctx);
    for (name, id, kind) in OBSERVED_PROPS {
        if let Err(e) = event_ctx.observe_property(name, kind.fmt(), *id) {
            eprintln!("[mpv] observe {} failed: {}", name, e);
        }
    }
    #[cfg(windows)]
    crate::mpv_session_win::observe(&event_ctx);
    spawn_event_loop(
        app.clone(),
        mpv_arc.clone(),
        event_ctx,
        preload.clone(),
        want_embed,
        args.mac_edr.unwrap_or(false),
    );

    eprintln!(
        "[harbor::mpv] loadfile source_kind={}",
        source_kind(&args.url)
    );
    mpv_argv_command(&*mpv_arc, &["loadfile", &args.url, "replace"]).map_err(|e| {
        eprintln!("[harbor::mpv] loadfile FAILED: {}", e);
        format!("loadfile: {}", e)
    })?;
    eprintln!("[harbor::mpv] loadfile OK");

    // `loadfile replace` clears tracks added to the previous playlist entry,
    // so explicit sidecars must be attached after the video is loaded.
    // This is required for sidecars whose filename differs from the video and
    // therefore cannot be discovered by mpv's `sub-auto` matching alone.
    if let Some(subs) = &args.subtitles {
        for subtitle in subs {
            let url = subtitle.url.replace('\\', "/");
            if let Err(error) = mpv_argv_command(&mpv_arc, &["sub-add", &url, "auto"]) {
                eprintln!(
                    "[harbor::mpv] sub-add failed for {}: {}",
                    crate::log_privacy::scrub(&url),
                    error
                );
            }
        }
    }
    attach_local_sidecars(&mpv_arc, &args.url);

    *g = Some(MpvSession {
        preload,
        mpv: mpv_arc,
        is_live,
        #[cfg(windows)]
        embedded: embed_hwnd.is_some(),
    });
    drop(g);

    #[cfg(windows)]
    if embed_hwnd.is_some() {
        crate::mpv_window_win::place_when_ready(&app);
    }
    Ok(())
}

#[cfg(target_os = "macos")]
fn apply_mac_edr(app: &AppHandle, mpv: &Arc<Mpv>, active: bool) {
    let primaries = mpv
        .get_property::<String>("video-params/primaries")
        .unwrap_or_default();
    let bt2020 = primaries == "bt.2020";
    if active {
        let _ = mpv.set_property("icc-profile-auto", "no");
        let _ = mpv.set_property("target-prim", if bt2020 { "bt.2020" } else { "display-p3" });
        let _ = mpv.set_property("target-trc", "pq");
        let _ = mpv.set_property("target-peak", "auto");
    } else {
        let _ = mpv.set_property("target-trc", "auto");
        let _ = mpv.set_property("target-prim", "auto");
        let _ = mpv.set_property("target-peak", "auto");
    }
    let _ = app.run_on_main_thread(move || {
        crate::mpv_render_mac::set_hdr_active(active, bt2020);
    });
}

const MPV_EVENT_MAX_CONSECUTIVE_ERRORS: u32 = 12;

#[derive(Default)]
struct EventErrorBackoff {
    consecutive: u32,
}

impl EventErrorBackoff {
    fn reset(&mut self) {
        self.consecutive = 0;
    }

    fn next_delay(&mut self) -> Option<Duration> {
        self.consecutive = self.consecutive.saturating_add(1);
        if self.consecutive >= MPV_EVENT_MAX_CONSECUTIVE_ERRORS {
            return None;
        }
        let shift = self.consecutive.saturating_sub(1).min(5);
        Some(Duration::from_millis((40_u64 << shift).min(1_000)))
    }
}

fn record_event_poll_success(backoff: &mut EventErrorBackoff) {
    backoff.reset();
}

fn spawn_event_loop(
    app: AppHandle,
    mpv_keepalive: Arc<Mpv>,
    mut ctx: EventContext,
    preload: Arc<crate::mpv_preload::PreloadSelection>,
    embedded: bool,
    mac_edr: bool,
) {
    std::thread::spawn(move || {
        let mut reading = crate::usage::Reading::default();
        let log = app.path().app_data_dir().ok().and_then(|dir| {
            std::fs::create_dir_all(&dir).ok()?;
            crate::log_privacy::start_log(&dir.join("harbor-mpv.log")).ok()
        });
        let mut last_timepos: Option<std::time::Instant> = None;
        #[cfg(windows)]
        let mut watch = embedded.then(|| crate::mpv_session_win::Watch::new(app.clone()));
        #[cfg(not(windows))]
        let _ = embedded;
        #[cfg(not(target_os = "macos"))]
        let _ = mac_edr;
        let mut error_backoff = EventErrorBackoff::default();
        loop {
            let timeout = 0.5;
            #[cfg(windows)]
            if let Some(watch) = &mut watch {
                watch.tick(&mpv_keepalive);
            }
            preload.expire(|id| unsafe {
                libmpv2_sys::mpv_hook_continue(mpv_keepalive.ctx.as_ptr(), id);
            });
            reading.tick(|| {
                let path = mpv_keepalive.get_property::<String>("path").ok()?;
                Some((path, mpv_keepalive.get_property::<i64>("cache-speed").ok()?))
            });
            let res = ctx.wait_event(preload.poll_timeout(timeout));
            match res {
                Some(Ok(event)) => {
                    record_event_poll_success(&mut error_backoff);
                    #[cfg(windows)]
                    if watch.as_mut().is_some_and(|watch| watch.on_event(&event)) {
                        continue;
                    }
                    // libmpv2 exposes newer C events through Deprecated(raw).
                    if let Event::Deprecated(raw) = &event {
                        if raw.event_id == libmpv2_sys::mpv_event_id_MPV_EVENT_HOOK
                            && !raw.data.is_null()
                        {
                            let hook =
                                unsafe { &*(raw.data as *const libmpv2_sys::mpv_event_hook) };
                            let token = preload.begin(hook.id);
                            let tracks = mpv_keepalive
                                .get_property::<MpvNode>("track-list")
                                .map(mpv_node_to_json)
                                .unwrap_or_else(|_| json!([]));
                            let path = mpv_keepalive.get_property::<String>("path").ok();
                            if app.emit("mpv://event", json!({
                                "event": "preloaded", "token": token, "tracks": tracks, "path": path
                            })).is_err() {
                                preload.finish(&token, |id| unsafe {
                                    libmpv2_sys::mpv_hook_continue(mpv_keepalive.ctx.as_ptr(), id);
                                });
                            }
                            continue;
                        }
                    }
                    if let Event::LogMessage {
                        prefix,
                        level,
                        text,
                        ..
                    } = &event
                    {
                        if let Some(log) = &log {
                            let _ = log.try_send(format!("[{prefix}] {level}: {text}"));
                        }
                    }
                    let mut shutdown = false;
                    if matches!(event, Event::Shutdown) {
                        shutdown = true;
                    }
                    if let Event::EndFile(reason) = &event {
                        eprintln!("[harbor::mpv] end-file reason={:?}", reason);
                    }
                    if let Event::PropertyChange { name, .. } = &event {
                        if *name == "time-pos" {
                            let now = std::time::Instant::now();
                            if let Some(prev) = last_timepos {
                                if now.duration_since(prev).as_millis() < 200 {
                                    continue;
                                }
                            }
                            last_timepos = Some(now);
                        }
                    }
                    #[cfg(target_os = "macos")]
                    if mac_edr {
                        if let Event::PropertyChange { name, .. } = &event {
                            if *name == "video-params/gamma" {
                                let gamma = mpv_keepalive
                                    .get_property::<String>("video-params/gamma")
                                    .unwrap_or_default();
                                if !gamma.is_empty() {
                                    let active = gamma == "pq" || gamma == "hlg";
                                    apply_mac_edr(&app, &mpv_keepalive, active);
                                }
                            }
                        }
                    }
                    if let Event::PropertyChange { name, change, .. } = &event {
                        if *name == "sub-text" && crate::captions::captions_is_open(&app) {
                            let text = match change {
                                PropertyData::Str(s) => s.to_string(),
                                PropertyData::OsdStr(s) => s.to_string(),
                                _ => String::new(),
                            };
                            let _ = app.emit_to("harbor-captions", "captions://text", text);
                        }
                    }
                    let payload = event_to_payload(event);
                    if let Some(p) = payload {
                        let _ = app.emit("mpv://event", p);
                    }
                    if shutdown {
                        break;
                    }
                }
                Some(Err(e)) => {
                    let delay = error_backoff.next_delay();
                    if error_backoff.consecutive == 1 || error_backoff.consecutive.is_power_of_two()
                    {
                        eprintln!(
                            "[mpv] event error (consecutive={}): {}",
                            error_backoff.consecutive, e
                        );
                    }
                    if matches!(e, libmpv2::Error::Raw(-13 | -16)) {
                        let _ = app.emit(
                            "mpv://event",
                            json!({ "event": "end-file", "reason": "error" }),
                        );
                    }
                    match delay {
                        Some(delay) => std::thread::sleep(delay),
                        None => {
                            let _ = app.emit(
                                "mpv://event",
                                json!({
                                    "event": "player-failure",
                                    "reason": "persistent-event-errors",
                                }),
                            );
                            break;
                        }
                    }
                }
                None => record_event_poll_success(&mut error_backoff),
            }
        }
        drop(mpv_keepalive);
    });
}

fn event_to_payload(event: Event) -> Option<Value> {
    match event {
        Event::PropertyChange { name, change, .. } => {
            let data = match change {
                PropertyData::Str(s) => Value::String(s.to_string()),
                PropertyData::OsdStr(s) => Value::String(s.to_string()),
                PropertyData::Flag(b) => Value::Bool(b),
                PropertyData::Int64(i) => json!(i),
                PropertyData::Double(f) => json!(f),
                PropertyData::Node(n) => mpv_node_to_json(n),
            };
            Some(json!({ "event": "property-change", "name": name, "data": data }))
        }
        Event::EndFile(reason) => {
            let reason = match reason {
                0 => "eof",
                2 => "stop",
                3 => "quit",
                4 => "error",
                5 => "redirect",
                _ => "other",
            };
            Some(json!({ "event": "end-file", "reason": reason }))
        }
        Event::FileLoaded => Some(json!({ "event": "file-loaded" })),
        Event::PlaybackRestart => Some(json!({ "event": "playback-restart" })),
        Event::Seek => Some(json!({ "event": "seek" })),
        Event::Shutdown => Some(json!({ "event": "shutdown" })),
        Event::LogMessage {
            prefix,
            level,
            text,
            ..
        } if matches!(level, "fatal" | "error" | "warn") => Some(
            json!({ "event": "log", "prefix": crate::log_privacy::scrub(prefix), "level": level, "text": crate::log_privacy::scrub(text) }),
        ),
        _ => None,
    }
}

fn mpv_node_to_json(node: MpvNode) -> Value {
    match node {
        MpvNode::None => Value::Null,
        MpvNode::String(s) => Value::String(s),
        MpvNode::Flag(b) => Value::Bool(b),
        MpvNode::Int64(i) => json!(i),
        MpvNode::Double(f) => json!(f),
        MpvNode::ArrayIter(it) => Value::Array(it.map(mpv_node_to_json).collect()),
        MpvNode::MapIter(it) => {
            let mut obj = serde_json::Map::new();
            for (k, v) in it {
                obj.insert(k, mpv_node_to_json(v));
            }
            Value::Object(obj)
        }
    }
}

#[tauri::command]
pub async fn mpv_select_preloaded_tracks(
    state: State<'_, MpvState>,
    token: String,
    audio_id: Option<String>,
    subtitle_id: Option<String>,
) -> Result<bool, String> {
    let (mpv, preload) = {
        let g = state.inner.lock().await;
        let session = g.as_ref().ok_or("mpv not started")?;
        (session.mpv.clone(), session.preload.clone())
    };
    tauri::async_runtime::spawn_blocking(move || {
        preload.finish(&token, |id| {
            if let Some(aid) = audio_id
                .as_deref()
                .filter(|s| s.parse::<u32>().is_ok_and(|n| n > 0))
            {
                let _ = mpv.set_property("aid", aid);
            }
            if let Some(sid) = subtitle_id
                .as_deref()
                .filter(|s| *s == "no" || s.parse::<u32>().is_ok_and(|n| n > 0))
            {
                let _ = mpv.set_property("sid", sid);
            }
            // The session owns the handle and the matching pending hook.
            unsafe {
                libmpv2_sys::mpv_hook_continue(mpv.ctx.as_ptr(), id);
            }
        })
    })
    .await
    .map_err(|e| e.to_string())
}

#[tauri::command]
pub async fn mpv_command(state: State<'_, MpvState>, cmd: Vec<Value>) -> Result<(), String> {
    let (mpv, is_live) = {
        let g = state.inner.lock().await;
        let s = g.as_ref().ok_or_else(|| "mpv not started".to_string())?;
        (s.mpv.clone(), s.is_live)
    };
    if cmd.is_empty() {
        return Err("empty command".into());
    }
    let head = cmd[0]
        .as_str()
        .ok_or_else(|| "first arg must be string".to_string())?;
    if !MPV_ALLOWED_COMMANDS.contains(&head) {
        return Err(format!("mpv command not allowed: {}", head));
    }
    let tail: Vec<String> = cmd[1..].iter().map(value_to_arg).collect();
    if head == "loadfile" && !is_live {
        if let Some(url) = tail.first() {
            let _ = mpv.set_property("network-timeout", network_timeout_for(url));
        }
    }
    let mut argv: Vec<&str> = Vec::with_capacity(tail.len() + 1);
    argv.push(head);
    for s in &tail {
        argv.push(s.as_str());
    }
    mpv_argv_command(&mpv, &argv)?;
    if head == "loadfile" {
        if let Some(url) = tail.first() {
            attach_local_sidecars(&mpv, url);
        }
    }
    Ok(())
}

fn attach_local_sidecars(mpv: &Mpv, url: &str) {
    if url.contains("://") {
        return;
    }
    for subtitle in crate::local_lib::adjacent_subtitles(std::path::Path::new(url)) {
        let normalized = subtitle.replace('\\', "/");
        if let Err(error) = mpv_argv_command(mpv, &["sub-add", &normalized, "auto"]) {
            eprintln!(
                "[harbor::mpv] adjacent sub-add failed for {}: {}",
                normalized, error
            );
        }
    }
}

const MPV_ALLOWED_COMMANDS: &[&str] = &[
    "af",
    "vf",
    "seek",
    "stop",
    "frame-step",
    "frame-back-step",
    "loadfile",
    "ao-reload",
    // Auto-sync's live tap writes the buffered minute to a temp file.
    "dump-cache",
    // Writes a line into mpv's log, which is the only log a release build keeps.
    // The player uses it to name the control behind each pause/play so a user's
    // log explains itself.
    "print-text",
];

fn mpv_property_blocked(name: &str) -> bool {
    let n = name.to_ascii_lowercase();
    let n = n
        .strip_prefix("options/")
        .or_else(|| n.strip_prefix("file-local-options/"))
        .unwrap_or(&n);
    const BLOCKED: &[&str] = &[
        "script",
        "input-",
        "load-scripts",
        "ytdl-raw",
        "screenshot-directory",
        "screenshot-template",
        "sub-add",
        "log-file",
        "terminal",
    ];
    BLOCKED.iter().any(|b| n.starts_with(b))
}

fn value_to_arg(v: &Value) -> String {
    match v {
        Value::String(s) => s.clone(),
        Value::Bool(b) => {
            if *b {
                "yes".into()
            } else {
                "no".into()
            }
        }
        Value::Number(n) => n.to_string(),
        Value::Null => String::new(),
        _ => v.to_string(),
    }
}

#[tauri::command]
pub async fn mpv_set_property(
    state: State<'_, MpvState>,
    name: String,
    value: Value,
) -> Result<(), String> {
    let (mpv, is_live) = {
        let g = state.inner.lock().await;
        let session = g.as_ref().ok_or_else(|| "mpv not started".to_string())?;
        (session.mpv.clone(), session.is_live)
    };
    if mpv_property_blocked(&name) {
        return Err(format!("mpv property not allowed: {}", name));
    }
    let str_val = value_to_arg(&value);
    let audio_switch = name == "aid"
        && str_val != "no"
        && !is_live
        && mpv.get_property::<String>("aid").ok().as_deref() != Some(str_val.as_str());
    mpv.set_property(&name, str_val.as_str())
        .map_err(|e| format!("set {}: {}", name, e))?;
    // With a large demuxer readahead (Harbor's steady-state buffer), mpv holds
    // the newly selected audio until the cache drains when its refresh seek
    // cannot be issued (mpv-player/mpv#18371), leaving minutes of silence. The
    // same-position seek a viewer uses to recover restarts the demuxer at the
    // current frame and starts the new track immediately.
    if audio_switch {
        resync_audio_after_switch(&mpv);
    }
    Ok(())
}

fn resync_audio_after_switch(mpv: &Mpv) {
    let Ok(pos) = mpv.get_property::<f64>("time-pos") else {
        return;
    };
    if !pos.is_finite() || pos <= 0.0 {
        return;
    }
    let pos = pos.to_string();
    let _ = mpv_argv_command(mpv, &["seek", &pos, "absolute+exact"]);
}

#[tauri::command]
pub async fn mpv_get_property(state: State<'_, MpvState>, name: String) -> Result<Value, String> {
    let mpv = {
        let g = state.inner.lock().await;
        g.as_ref()
            .map(|s| s.mpv.clone())
            .ok_or_else(|| "mpv not started".to_string())?
    };
    let s = mpv
        .get_property::<String>(&name)
        .map_err(|e| format!("get {}: {}", name, e))?;
    Ok(match s.parse::<f64>() {
        Ok(n) if n.is_finite() => serde_json::json!(n),
        _ => Value::String(s),
    })
}

/// Read structured seekable cache ranges from mpv as a real node array.
/// mpv_get_property reads properties as strings and cannot represent arrays.
#[tauri::command]
pub async fn mpv_get_seekable_ranges(state: State<'_, MpvState>) -> Result<Value, String> {
    let mpv = {
        let g = state.inner.lock().await;
        g.as_ref()
            .map(|s| s.mpv.clone())
            .ok_or_else(|| "mpv not started".to_string())?
    };
    // Some mpv builds expose the ranges only as a field of the cache-state node.
    let node: MpvNode = mpv
        .get_property("demuxer-cache-state")
        .map_err(|_| "seekable-ranges-unavailable".to_string())?;
    let mut state = mpv_node_to_json(node);
    state.get_mut("seekable-ranges")
        .filter(|ranges| ranges.is_array())
        .map(Value::take)
        .ok_or_else(|| "seekable-ranges-invalid".to_string())
}

/// Reads a list option such as `sub-ass-style-overrides` item by item. `mpv_get_property`
/// returns mpv's text form, which doesn't escape commas inside items, so writing that text
/// back would split an item like `FontName=Comic, Neue` in two.
#[tauri::command]
pub async fn mpv_get_property_list(
    state: State<'_, MpvState>,
    name: String,
) -> Result<Vec<String>, String> {
    let mpv = {
        let g = state.inner.lock().await;
        g.as_ref()
            .map(|s| s.mpv.clone())
            .ok_or_else(|| "mpv not started".to_string())?
    };
    let node: MpvNode = mpv
        .get_property(&name)
        .map_err(|e| format!("get {}: {}", name, e))?;
    node.array()
        .and_then(|items| items.map(|item| item.str().map(str::to_string)).collect())
        .ok_or_else(|| format!("{} is not a list of text", name))
}

/// Descriptions of the passes mpv's video output is currently running, taken
/// from `vo-passes`. `glsl-shaders` only echoes back what was requested, so a
/// chain that failed to compile still reads as active there. This is what the
/// video output actually resolved, which is the only way to tell them apart.
///
/// `vo-passes` is a node map with `fresh` and `redraw` arrays of
/// `{desc, last, avg, peak, count, samples}`.
#[tauri::command]
pub async fn mpv_vo_passes(state: State<'_, MpvState>) -> Result<Vec<String>, String> {
    let mpv = {
        let g = state.inner.lock().await;
        g.as_ref()
            .map(|s| s.mpv.clone())
            .ok_or_else(|| "mpv not started".to_string())?
    };
    let node: MpvNode = mpv
        .get_property("vo-passes")
        .map_err(|e| format!("get vo-passes: {}", e))?;
    let mut descs = Vec::new();
    if let Some(top) = node.map() {
        for (key, value) in top {
            if key != "fresh" && key != "redraw" {
                continue;
            }
            let Some(entries) = value.array() else {
                continue;
            };
            for entry in entries {
                let Some(entry) = entry.map() else { continue };
                for (field, value) in entry {
                    if field == "desc" {
                        if let Some(text) = value.str() {
                            descs.push(text.to_string());
                        }
                    }
                }
            }
        }
    }
    descs.sort();
    descs.dedup();
    Ok(descs)
}

#[tauri::command]
pub async fn mpv_set_geometry(
    app: AppHandle,
    state: State<'_, MpvState>,
    geom: MpvGeometry,
) -> Result<(), String> {
    // The detached window owns the live surface and resizes it through its own
    // fit command. Late geometry updates from Harbor must not move that surface.
    if app
        .state::<crate::pip_window::PipWindowState>()
        .active
        .load(std::sync::atomic::Ordering::SeqCst)
    {
        #[cfg(windows)]
        crate::mpv_window_win::remember(geom);
        return Ok(());
    }
    #[cfg(windows)]
    {
        if state.embedded().await {
            crate::mpv_window_win::place(&app, geom)?;
        }
        Ok(())
    }
    #[cfg(target_os = "macos")]
    {
        let _ = state;
        app.run_on_main_thread(move || {
            if let Err(error) = crate::mpv_render_mac::resize_to(geom) {
                eprintln!("[harbor::mpv] macOS resize rejected: {error}");
            }
        })
        .map_err(|error| format!("failed to schedule macOS mpv resize: {error}"))?;
        Ok(())
    }
    #[cfg(not(any(windows, target_os = "macos")))]
    {
        let _ = (state, geom);
        Ok(())
    }
}

#[tauri::command]
pub fn mpv_export_log(app: AppHandle) -> Result<String, String> {
    use tauri::Manager;
    let src = app
        .path()
        .app_data_dir()
        .map_err(|e| e.to_string())?
        .join("harbor-mpv.log");
    if !src.exists() {
        return Err("No player log yet. Play something first, then export.".into());
    }
    let dl = app.path().download_dir().map_err(|e| e.to_string())?;
    let dst = dl.join("harbor-mpv-log.txt");
    let raw = std::fs::read(&src).map_err(|e| format!("read: {}", e))?;
    let scrubbed = crate::log_privacy::scrub(&String::from_utf8_lossy(&raw));
    std::fs::write(&dst, scrubbed).map_err(|e| format!("write: {}", e))?;
    Ok(dst.to_string_lossy().into_owned())
}

#[derive(serde::Serialize)]
pub struct LogChunk {
    text: String,
    next: u64,
}

const LOG_CHUNK: u64 = 48 * 1024;

/// Whole lines of the log written from `offset` on, or its last part without one.
fn read_log_chunk(path: &std::path::Path, offset: Option<u64>) -> std::io::Result<LogChunk> {
    use std::io::{Read, Seek, SeekFrom};
    let mut file = std::fs::File::open(path)?;
    let len = file.metadata()?.len();
    // A new playback starts the log over, which leaves an old offset past its end.
    let from = offset.filter(|o| *o <= len);
    let start = from.unwrap_or(0).max(len.saturating_sub(LOG_CHUNK));
    file.seek(SeekFrom::Start(start))?;
    let mut raw = Vec::new();
    file.take(len - start).read_to_end(&mut raw)?;
    let end = raw.iter().rposition(|b| *b == b'\n').map_or(0, |i| i + 1);
    let next = start + end as u64;
    // Starting in the middle of the file means starting in the middle of a line.
    let skip = if start > 0 && from != Some(start) {
        raw[..end].iter().position(|b| *b == b'\n').map_or(0, |i| i + 1)
    } else {
        0
    };
    Ok(LogChunk {
        text: crate::log_privacy::scrub(&String::from_utf8_lossy(&raw[skip..end])),
        next,
    })
}

/// What the player console shows; scrubbed like an exported log.
#[tauri::command(async)]
pub fn mpv_log_since(app: AppHandle, offset: Option<u64>) -> Result<LogChunk, String> {
    use tauri::Manager;
    let dir = app.path().app_data_dir().map_err(|e| e.to_string())?;
    read_log_chunk(&dir.join("harbor-mpv.log"), offset).map_err(|e| e.to_string())
}

#[tauri::command]
pub async fn mpv_force_below(app: AppHandle) -> Result<(), String> {
    #[cfg(windows)]
    crate::mpv_window_win::force_below(&app)?;
    #[cfg(not(windows))]
    let _ = app;
    Ok(())
}

#[tauri::command]
pub async fn mpv_save_screenshot(
    state: State<'_, MpvState>,
    path: String,
) -> Result<String, String> {
    let mpv = {
        let g = state.inner.lock().await;
        g.as_ref()
            .map(|s| s.mpv.clone())
            .ok_or_else(|| "mpv not started".to_string())?
    };
    if let Some(parent) = std::path::Path::new(&path).parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let _ = mpv.set_property("screenshot-format", "png");
    let _ = mpv.set_property("screenshot-png-compression", "3");
    let _ = mpv.set_property("screenshot-sw", "yes");
    mpv_argv_command(&mpv, &["screenshot-to-file", path.as_str(), "video"])
        .map_err(|e| format!("screenshot-to-file: {}", e))?;
    let target = std::path::Path::new(&path).to_path_buf();
    let mut waited = 0u64;
    while waited < 3000 {
        if target.exists() {
            if let Ok(meta) = std::fs::metadata(&target) {
                if meta.len() > 0 {
                    return Ok(path);
                }
            }
        }
        tokio::time::sleep(Duration::from_millis(40)).await;
        waited += 40;
    }
    Err("screenshot did not finish writing".to_string())
}

struct GifSession {
    dir: PathBuf,
    stop: Arc<std::sync::atomic::AtomicBool>,
    handle: tokio::task::JoinHandle<()>,
    captured_ms: Arc<std::sync::atomic::AtomicU64>,
}

static GIF_SESSION: std::sync::OnceLock<std::sync::Mutex<Option<GifSession>>> =
    std::sync::OnceLock::new();

fn gif_slot() -> &'static std::sync::Mutex<Option<GifSession>> {
    GIF_SESSION.get_or_init(|| std::sync::Mutex::new(None))
}

const GIF_FRAME_INTERVAL_MS: u64 = 50;
const GIF_MAX_FRAMES: u32 = 600;
const GIF_FALLBACK_FPS: f64 = 12.0;

#[derive(Serialize)]
pub struct GifResult {
    path: String,
    frames: u32,
}

#[tauri::command]
pub async fn mpv_gif_start(state: State<'_, MpvState>) -> Result<(), String> {
    let mpv = {
        let g = state.inner.lock().await;
        g.as_ref()
            .map(|s| s.mpv.clone())
            .ok_or_else(|| "mpv not started".to_string())?
    };
    {
        let g = gif_slot().lock().map_err(|e| format!("gif lock: {}", e))?;
        if g.is_some() {
            return Err("already recording".into());
        }
    }
    let dir = std::env::temp_dir().join(format!("harbor-gif-{}", Uuid::new_v4()));
    std::fs::create_dir_all(&dir).map_err(|e| format!("create temp dir: {}", e))?;
    let stop = Arc::new(std::sync::atomic::AtomicBool::new(false));
    let stop_task = stop.clone();
    let dir_task = dir.clone();
    let captured_ms = Arc::new(std::sync::atomic::AtomicU64::new(0));
    let captured_task = captured_ms.clone();
    let handle = tokio::spawn(async move {
        let started = std::time::Instant::now();
        let _ = mpv.set_property("screenshot-format", "jpg");
        let _ = mpv.set_property("screenshot-jpeg-quality", "92");
        let _ = mpv.set_property("screenshot-sw", "yes");
        let mut frame: u32 = 0;
        while !stop_task.load(std::sync::atomic::Ordering::Relaxed) && frame < GIF_MAX_FRAMES {
            let path = dir_task.join(format!("f{:05}.jpg", frame));
            let p = path.to_string_lossy().to_string();
            if mpv_argv_command(&mpv, &["screenshot-to-file", p.as_str(), "video"]).is_ok() {
                frame += 1;
                captured_task.store(
                    started.elapsed().as_millis() as u64,
                    std::sync::atomic::Ordering::Relaxed,
                );
            }
            tokio::time::sleep(Duration::from_millis(GIF_FRAME_INTERVAL_MS)).await;
        }
    });
    *gif_slot().lock().map_err(|e| format!("gif lock: {}", e))? = Some(GifSession {
        dir,
        stop,
        handle,
        captured_ms,
    });
    Ok(())
}

#[tauri::command]
pub async fn mpv_gif_abort() -> Result<(), String> {
    let session = {
        gif_slot()
            .lock()
            .map_err(|e| format!("gif lock: {}", e))?
            .take()
    };
    if let Some(session) = session {
        session
            .stop
            .store(true, std::sync::atomic::Ordering::Relaxed);
        let _ = session.handle.await;
        let _ = std::fs::remove_dir_all(&session.dir);
    }
    Ok(())
}

#[tauri::command]
pub async fn mpv_gif_stop(out_path: String) -> Result<GifResult, String> {
    let session = {
        gif_slot()
            .lock()
            .map_err(|e| format!("gif lock: {}", e))?
            .take()
    };
    let Some(session) = session else {
        return Err("not recording".into());
    };
    session
        .stop
        .store(true, std::sync::atomic::Ordering::Relaxed);
    let _ = session.handle.await;
    tokio::time::sleep(Duration::from_millis(300)).await;

    let mut frames: Vec<PathBuf> = std::fs::read_dir(&session.dir)
        .map_err(|e| format!("read temp dir: {}", e))?
        .filter_map(|e| e.ok().map(|e| e.path()))
        .filter(|p| p.extension().and_then(|x| x.to_str()) == Some("jpg"))
        .collect();
    frames.sort();
    if frames.is_empty() {
        let _ = std::fs::remove_dir_all(&session.dir);
        return Err("no frames captured".into());
    }

    let window_ms = session
        .captured_ms
        .load(std::sync::atomic::Ordering::Relaxed);
    let n = frames.len() as f64;
    let fps = if n >= 2.0 && window_ms >= 200 {
        (n / (window_ms as f64 / 1000.0)).clamp(2.0, 30.0)
    } else {
        GIF_FALLBACK_FPS
    };
    let dur = 1.0_f64 / fps;

    let ffmpeg = crate::transcode::locate_ffmpeg().ok_or_else(|| "ffmpeg not found".to_string())?;

    let list_path = session.dir.join("frames.txt");
    let mut list = String::new();
    for f in &frames {
        let name = f.file_name().and_then(|n| n.to_str()).unwrap_or_default();
        list.push_str(&format!("file '{}'\nduration {:.4}\n", name, dur));
    }
    if let Some(last) = frames.last() {
        let name = last
            .file_name()
            .and_then(|n| n.to_str())
            .unwrap_or_default();
        list.push_str(&format!("file '{}'\n", name));
    }
    std::fs::write(&list_path, list).map_err(|e| format!("write list: {}", e))?;

    if let Some(parent) = std::path::Path::new(&out_path).parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let palette = session.dir.join("palette.png");
    let list_str = list_path.to_string_lossy().to_string();
    let palette_str = palette.to_string_lossy().to_string();
    let vf_pal = format!(
        "fps={:.3},scale=640:-2:flags=lanczos,palettegen=stats_mode=diff",
        fps
    );
    let lavfi = format!(
        "fps={:.3},scale=640:-2:flags=lanczos[x];[x][1:v]paletteuse=dither=bayer:bayer_scale=3",
        fps
    );

    let pass1 = run_gif_ffmpeg(
        &ffmpeg,
        &[
            "-y",
            "-f",
            "concat",
            "-safe",
            "0",
            "-i",
            &list_str,
            "-vf",
            &vf_pal,
            &palette_str,
        ],
    )
    .await;
    if let Err(e) = pass1 {
        let _ = std::fs::remove_dir_all(&session.dir);
        return Err(format!("palettegen: {}", e));
    }
    let pass2 = run_gif_ffmpeg(
        &ffmpeg,
        &[
            "-y",
            "-f",
            "concat",
            "-safe",
            "0",
            "-i",
            &list_str,
            "-i",
            &palette_str,
            "-lavfi",
            &lavfi,
            out_path.as_str(),
        ],
    )
    .await;
    let _ = std::fs::remove_dir_all(&session.dir);
    if let Err(e) = pass2 {
        return Err(format!("paletteuse: {}", e));
    }
    Ok(GifResult {
        path: out_path,
        frames: frames.len() as u32,
    })
}

/// Quitting ends the encoder too where helpers are tied to Harbor (Windows): it would
/// otherwise hold on to files that an update replaces.
async fn run_to_end(mut cmd: tokio::process::Command) -> std::io::Result<std::process::ExitStatus> {
    let mut child = cmd.spawn()?;
    crate::proc_guard::adopt(&child);
    child.wait().await
}

async fn run_gif_ffmpeg(ffmpeg: &std::path::Path, args: &[&str]) -> Result<(), String> {
    let mut cmd = tokio::process::Command::new(ffmpeg);
    cmd.args(args)
        .stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null());
    #[cfg(windows)]
    cmd.creation_flags(0x0800_0000);
    let status = run_to_end(cmd)
        .await
        .map_err(|e| format!("spawn ffmpeg: {}", e))?;
    if !status.success() {
        return Err(format!("ffmpeg exit {:?}", status.code()));
    }
    Ok(())
}

#[derive(Serialize)]
pub struct ClipResult {
    path: String,
    duration: f64,
}

#[tauri::command]
pub async fn mpv_clip_save(
    state: State<'_, MpvState>,
    with_subs: bool,
    before_sec: f64,
    out_path: String,
) -> Result<ClipResult, String> {
    let mpv = {
        let g = state.inner.lock().await;
        g.as_ref()
            .map(|s| s.mpv.clone())
            .ok_or_else(|| "mpv not started".to_string())?
    };
    let src = mpv
        .get_property::<String>("path")
        .map_err(|e| format!("no source path: {}", e))?;
    let pos: f64 = mpv
        .get_property::<String>("time-pos")
        .map_err(|e| format!("no position: {}", e))?
        .trim()
        .parse()
        .map_err(|_| "bad position".to_string())?;
    let start = (pos - before_sec).max(0.0);
    let dur = pos - start;
    if dur < 0.5 {
        return Err("not enough playback to clip yet".into());
    }

    let sub_external = if with_subs {
        mpv.get_property::<String>("current-tracks/sub/external-filename")
            .ok()
            .filter(|s| !s.trim().is_empty())
    } else {
        None
    };
    let sub_id = if with_subs {
        mpv.get_property::<String>("sid")
            .ok()
            .filter(|s| s.trim() != "no" && !s.trim().is_empty())
    } else {
        None
    };
    let sub_filter_sdh = with_subs
        && mpv
            .get_property::<String>("sub-filter-sdh")
            .map(|v| v.trim() == "yes")
            .unwrap_or(false);

    let mpv_bin = crate::thumbs::locate_mpv().ok_or_else(|| "mpv binary not found".to_string())?;
    if let Some(parent) = std::path::Path::new(&out_path).parent() {
        let _ = std::fs::create_dir_all(parent);
    }
    let _ = std::fs::remove_file(&out_path);

    let mut cmd = tokio::process::Command::new(&mpv_bin);
    cmd.arg("--no-terminal")
        .arg("--really-quiet")
        .arg("--no-config")
        .arg("--load-scripts=no")
        .arg("--cache=yes")
        .arg("--network-timeout=60")
        .arg(format!("--start={:.3}", start))
        .arg(format!("--length={:.3}", dur))
        .arg(format!("--o={}", out_path))
        .arg("--of=mp4")
        .arg("--ovc=libx264")
        .arg("--ovcopts=preset=veryfast,crf=18")
        .arg("--oac=aac")
        .arg("--oacopts=b=192k");
    if with_subs {
        if let Some(ext) = &sub_external {
            cmd.arg(format!("--sub-files={}", ext));
        } else if let Some(id) = &sub_id {
            cmd.arg(format!("--sid={}", id));
        }
        cmd.arg("--sub-visibility=yes");
        if sub_filter_sdh {
            cmd.arg("--sub-filter-sdh=yes");
        }
    } else {
        cmd.arg("--sid=no").arg("--no-sub");
    }
    cmd.arg(&src);
    cmd.stdin(std::process::Stdio::null())
        .stdout(std::process::Stdio::null())
        .stderr(std::process::Stdio::null());
    #[cfg(windows)]
    cmd.creation_flags(0x0800_0000);

    let status = run_to_end(cmd)
        .await
        .map_err(|e| format!("spawn mpv encode: {}", e))?;
    if !status.success() {
        let _ = std::fs::remove_file(&out_path);
        return Err(format!("clip encode failed (mpv exit {:?})", status.code()));
    }
    match std::fs::metadata(&out_path) {
        Ok(m) if m.len() > 0 => Ok(ClipResult {
            path: out_path,
            duration: dur,
        }),
        _ => Err("clip output missing".into()),
    }
}

#[tauri::command]
pub async fn mpv_screenshot_data_url(state: State<'_, MpvState>) -> Result<String, String> {
    use base64::{engine::general_purpose::STANDARD as B64, Engine as _};
    let mpv = {
        let g = state.inner.lock().await;
        g.as_ref()
            .map(|s| s.mpv.clone())
            .ok_or_else(|| "mpv not started".to_string())?
    };
    let temp = std::env::temp_dir().join(format!("harbor-cw-{}.jpg", Uuid::new_v4()));
    let path_str = temp.to_string_lossy().to_string();
    let _ = mpv.set_property("screenshot-format", "jpg");
    let _ = mpv.set_property("screenshot-jpeg-quality", "72");
    let _ = mpv.set_property("screenshot-high-bit-depth", "no");
    // X-Ray samples frequently. Software screenshots avoid reinitializing the
    // live video renderer for every sample, which can retain large 4K surfaces.
    let _ = mpv.set_property("screenshot-sw", "yes");
    mpv_argv_command(&mpv, &["screenshot-to-file", path_str.as_str(), "video"])
        .map_err(|e| format!("screenshot-to-file: {}", e))?;
    let mut waited = 0u64;
    while waited < 1500 {
        if temp.exists() {
            if let Ok(meta) = std::fs::metadata(&temp) {
                if meta.len() > 0 {
                    break;
                }
            }
        }
        tokio::time::sleep(Duration::from_millis(40)).await;
        waited += 40;
    }
    if !temp.exists() {
        return Err("screenshot file missing".to_string());
    }
    let bytes = std::fs::read(&temp).map_err(|e| format!("read: {}", e))?;
    let _ = std::fs::remove_file(&temp);
    if bytes.is_empty() {
        return Err("screenshot empty".to_string());
    }
    let encoded = B64.encode(&bytes);
    Ok(format!("data:image/jpeg;base64,{}", encoded))
}

#[tauri::command]
pub async fn mpv_on_pip_changed(
    _app: AppHandle,
    state: State<'_, MpvState>,
    entering: bool,
) -> Result<(), String> {
    let mpv = {
        let g = state.inner.lock().await;
        g.as_ref().map(|s| s.mpv.clone())
    };
    if let Some(m) = mpv {
        let _ = m.set_property("ontop", if entering { "yes" } else { "no" });
    }
    Ok(())
}

#[tauri::command]
pub async fn mpv_sub_add(
    state: State<'_, MpvState>,
    url: String,
    lang: Option<String>,
    title: Option<String>,
    select: Option<bool>,
) -> Result<(), String> {
    let mpv = {
        let g = state.inner.lock().await;
        g.as_ref()
            .map(|s| s.mpv.clone())
            .ok_or_else(|| "mpv not started".to_string())?
    };
    let url = url.replace('\\', "/");
    let flag = if select.unwrap_or(true) {
        "select"
    } else {
        "auto"
    };
    let title_input = title.filter(|s| !s.is_empty()).unwrap_or_default();
    let lang_owned = lang.filter(|s| !s.is_empty()).unwrap_or_default();
    let title_for_mpv = if !title_input.is_empty() {
        title_input
    } else if !lang_owned.is_empty() {
        lang_owned.clone()
    } else {
        "Subtitle".to_string()
    };
    let cmd_name = std::ffi::CString::new("sub-add").map_err(|e| format!("cstring: {}", e))?;
    let url_c = std::ffi::CString::new(url.as_str()).map_err(|e| format!("cstring url: {}", e))?;
    let flag_c = std::ffi::CString::new(flag).map_err(|e| format!("cstring flag: {}", e))?;
    let title_c = std::ffi::CString::new(title_for_mpv.as_str())
        .map_err(|e| format!("cstring title: {}", e))?;
    let lang_c = if lang_owned.is_empty() {
        None
    } else {
        Some(
            std::ffi::CString::new(lang_owned.as_str())
                .map_err(|e| format!("cstring lang: {}", e))?,
        )
    };
    let mut ptrs: Vec<*const std::os::raw::c_char> = vec![
        cmd_name.as_ptr(),
        url_c.as_ptr(),
        flag_c.as_ptr(),
        title_c.as_ptr(),
    ];
    if let Some(ref lc) = lang_c {
        ptrs.push(lc.as_ptr());
    }
    ptrs.push(std::ptr::null());
    let rc = unsafe { libmpv2_sys::mpv_command(mpv.ctx.as_ptr(), ptrs.as_mut_ptr()) };
    if rc < 0 {
        return Err(format!("sub-add failed: mpv_command rc={}", rc));
    }
    Ok(())
}

/// Remove an external subtitle track by its mpv track id.
///
/// A provider subtitle can be re-fetched (for example a translating addon that only
/// serves the finished file once it is ready). Removing the previous track first lets
/// the refreshed subtitle replace it instead of stacking a duplicate. mpv only allows
/// this for external subtitle files, which is exactly the case here.
#[tauri::command]
pub async fn mpv_sub_remove(state: State<'_, MpvState>, id: String) -> Result<(), String> {
    let mpv = {
        let g = state.inner.lock().await;
        g.as_ref()
            .map(|s| s.mpv.clone())
            .ok_or_else(|| "mpv not started".to_string())?
    };
    let id = id.trim();
    if id.is_empty() {
        return Err("sub-remove requires a track id".to_string());
    }
    mpv_argv_command(&mpv, &["sub-remove", id])
}

fn sub_cache_dir() -> PathBuf {
    let dir = std::env::temp_dir().join("harbor-subs");
    let _ = std::fs::create_dir_all(&dir);
    dir
}

fn subtitle_extension(
    url: &str,
    content_type: Option<&str>,
    format_hint: Option<&str>,
    bytes: &[u8],
) -> &'static str {
    match format_hint
        .unwrap_or_default()
        .trim()
        .to_ascii_lowercase()
        .as_str()
    {
        "ass" | "ssa" => return "ass",
        "vtt" | "webvtt" => return "vtt",
        "srt" | "subrip" => return "srt",
        _ => {}
    }
    let head_len = bytes.len().min(1024);
    let head = String::from_utf8_lossy(&bytes[..head_len]).to_ascii_lowercase();
    if head.contains("[script info]")
        || head.contains("[v4+ styles]")
        || head.contains("[v4 styles]")
    {
        return "ass";
    }
    if head.trim_start_matches('\u{feff}').starts_with("webvtt") {
        return "vtt";
    }
    let lower = url.to_lowercase();
    if lower.ends_with(".vtt") || content_type.is_some_and(|c| c.contains("vtt")) {
        return "vtt";
    }
    if lower.ends_with(".ass") || lower.ends_with(".ssa") {
        return "ass";
    }
    "srt"
}

fn normalize_subtitle_bytes(
    bytes: &[u8],
    encoding_hint: Option<&str>,
    lang: Option<&str>,
) -> Vec<u8> {
    if let Ok(text) = std::str::from_utf8(bytes) {
        return text.trim_start_matches('\u{feff}').as_bytes().to_vec();
    }

    let hinted =
        encoding_hint.and_then(|label| encoding_rs::Encoding::for_label(label.trim().as_bytes()));
    let language = lang.unwrap_or_default().trim().to_ascii_lowercase();
    let encoding = hinted.or_else(|| {
        if matches!(language.as_str(), "ar" | "ara" | "arabic") {
            encoding_rs::Encoding::for_label(b"windows-1256")
        } else {
            encoding_rs::Encoding::for_label(b"windows-1252")
        }
    });
    let Some(encoding) = encoding else {
        return String::from_utf8_lossy(bytes).into_owned().into_bytes();
    };
    let (text, _, _) = encoding.decode(bytes);
    text.trim_start_matches('\u{feff}').as_bytes().to_vec()
}

const SUBTITLE_NETWORK_LIMIT: usize = 12 * 1024 * 1024;
const SUBTITLE_ARCHIVE_LIMIT: u64 = 32 * 1024 * 1024;
const SUBTITLE_ENTRY_LIMIT: u64 = 4 * 1024 * 1024;
const SUBTITLE_ARCHIVE_ENTRIES: usize = 100;

fn is_zip_magic(bytes: &[u8]) -> bool {
    bytes.len() >= 4
        && (&bytes[..4] == b"PK\x03\x04"
            || &bytes[..4] == b"PK\x05\x06"
            || &bytes[..4] == b"PK\x07\x08")
}

fn extract_subtitle_from_zip(bytes: &[u8]) -> Result<Vec<u8>, String> {
    const SUB_EXTS: &[&str] = &["srt", "ass", "ssa", "vtt", "sub"];
    const ARCHIVE_EXTS: &[&str] = &["zip", "rar", "7z", "gz", "tgz", "bz2", "xz", "tar"];
    let mut archive = zip::ZipArchive::new(std::io::Cursor::new(bytes))
        .map_err(|_| "invalid subtitle archive".to_string())?;
    if archive.len() > SUBTITLE_ARCHIVE_ENTRIES {
        return Err("subtitle archive has too many entries".to_string());
    }
    let mut best: Option<(usize, u64, String)> = None;
    let mut total_size = 0u64;
    for i in 0..archive.len() {
        let entry = archive
            .by_index(i)
            .map_err(|_| "invalid subtitle archive entry")?;
        let safe_path = entry
            .enclosed_name()
            .ok_or_else(|| "unsafe subtitle archive path".to_string())?;
        if safe_path.is_absolute() {
            return Err("unsafe absolute subtitle archive path".to_string());
        }
        if entry.is_dir() {
            continue;
        }
        total_size = total_size.saturating_add(entry.size());
        if total_size > SUBTITLE_ARCHIVE_LIMIT {
            return Err("subtitle archive inflated size limit exceeded".to_string());
        }
        let name = safe_path.to_string_lossy().to_ascii_lowercase();
        let ext = name.rsplit('.').next().unwrap_or("");
        if ARCHIVE_EXTS.contains(&ext) {
            return Err("nested subtitle archive rejected".to_string());
        }
        if SUB_EXTS.contains(&ext) {
            let size = entry.size();
            if size > SUBTITLE_ENTRY_LIMIT {
                return Err("subtitle archive entry size limit exceeded".to_string());
            }
            if best.as_ref().is_none_or(|(_, best_size, best_name)| {
                size > *best_size || (size == *best_size && name < *best_name)
            }) {
                best = Some((i, size, name));
            }
        }
    }
    let (idx, _, _) = best.ok_or_else(|| "subtitle archive is empty".to_string())?;
    let mut file = archive
        .by_index(idx)
        .map_err(|_| "invalid subtitle archive entry")?;
    let mut out = Vec::with_capacity(file.size() as usize);
    let mut limited = std::io::Read::take(&mut file, SUBTITLE_ENTRY_LIMIT + 1);
    std::io::Read::read_to_end(&mut limited, &mut out)
        .map_err(|_| "subtitle archive extraction failed".to_string())?;
    if out.len() as u64 > SUBTITLE_ENTRY_LIMIT {
        return Err("subtitle archive entry size limit exceeded".to_string());
    }
    if is_zip_magic(&out) {
        return Err("nested subtitle archive rejected".to_string());
    }
    Ok(out)
}

fn prepare_subtitle_download(
    url: &str,
    content_type: Option<&str>,
    format_hint: Option<&str>,
    encoding_hint: Option<&str>,
    lang: Option<&str>,
    bytes: &[u8],
) -> (&'static str, Vec<u8>) {
    let normalized = normalize_subtitle_bytes(bytes, encoding_hint, lang);
    let extension = subtitle_extension(url, content_type, format_hint, &normalized);
    (extension, normalized)
}

#[cfg(test)]
mod subtitle_download_tests {
    use super::{
        extract_subtitle_from_zip, normalize_subtitle_bytes, prepare_subtitle_download,
        subtitle_extension, SUBTITLE_ARCHIVE_ENTRIES,
    };
    use std::io::{Cursor, Write};

    fn make_zip(entries: &[(&str, &[u8])]) -> Vec<u8> {
        let mut cursor = Cursor::new(Vec::new());
        {
            let mut archive = zip::ZipWriter::new(&mut cursor);
            let options = zip::write::SimpleFileOptions::default();
            for (name, body) in entries {
                archive.start_file(*name, options).unwrap();
                archive.write_all(body).unwrap();
            }
            archive.finish().unwrap();
        }
        cursor.into_inner()
    }

    #[test]
    fn uses_explicit_ass_format_when_download_url_has_no_extension() {
        let body = b"[Script Info]\nTitle: Styled\n[V4+ Styles]\n";
        assert_eq!(
            subtitle_extension(
                "https://example.test/download?id=42",
                Some("application/octet-stream"),
                Some("ass"),
                body,
            ),
            "ass",
        );
    }

    #[test]
    fn detects_ass_from_content_when_provider_omits_format() {
        let body = b"[Script Info]\nTitle: Styled\n[V4+ Styles]\n";
        assert_eq!(
            subtitle_extension(
                "https://example.test/download?id=42",
                Some("text/plain"),
                None,
                body,
            ),
            "ass",
        );
    }

    #[test]
    fn converts_windows_1256_arabic_to_utf8() {
        let windows_1256 = [
            0xe3, 0xd1, 0xcd, 0xc8, 0xc7, 0x20, 0xc8, 0xc7, 0xe1, 0xda, 0xc7, 0xe1, 0xe3,
        ];
        let utf8 = normalize_subtitle_bytes(&windows_1256, Some("windows-1256"), Some("ar"));
        assert_eq!(String::from_utf8(utf8).unwrap(), "مرحبا بالعالم");
    }

    #[test]
    fn uses_arabic_language_as_legacy_encoding_fallback() {
        let windows_1256 = [
            0xe3, 0xd1, 0xcd, 0xc8, 0xc7, 0x20, 0xc8, 0xc7, 0xe1, 0xda, 0xc7, 0xe1, 0xe3,
        ];
        let utf8 = normalize_subtitle_bytes(&windows_1256, None, Some("ara"));
        assert_eq!(String::from_utf8(utf8).unwrap(), "مرحبا بالعالم");
    }

    #[test]
    fn converts_utf16_little_endian_bom_to_utf8() {
        let utf16 = [0xff, 0xfe, b'H', 0x00, b'i', 0x00];
        let utf8 = normalize_subtitle_bytes(&utf16, None, None);
        assert_eq!(String::from_utf8(utf8).unwrap(), "Hi");
    }

    #[test]
    fn detects_ass_after_utf16_normalization() {
        let text = "[Script Info]\nTitle: Styled\n";
        let mut utf16 = vec![0xff, 0xfe];
        for unit in text.encode_utf16() {
            utf16.extend_from_slice(&unit.to_le_bytes());
        }
        let normalized = normalize_subtitle_bytes(&utf16, None, None);
        assert_eq!(
            subtitle_extension("https://example.test/download", None, None, &normalized),
            "ass",
        );
    }

    #[test]
    fn download_preparation_detects_utf16_ass_before_writing() {
        let text = "[Script Info]\nTitle: Styled\n";
        let mut utf16 = vec![0xff, 0xfe];
        for unit in text.encode_utf16() {
            utf16.extend_from_slice(&unit.to_le_bytes());
        }
        let (extension, normalized) = prepare_subtitle_download(
            "https://example.test/download",
            None,
            None,
            None,
            None,
            &utf16,
        );
        assert_eq!(extension, "ass");
        assert_eq!(String::from_utf8(normalized).unwrap(), text);
    }

    #[test]
    fn safe_zip_rejects_traversal_and_nested_archives() {
        let traversal = make_zip(&[("../escape.srt", b"subtitle")]);
        assert!(extract_subtitle_from_zip(&traversal)
            .unwrap_err()
            .contains("unsafe subtitle archive path"));

        let nested = make_zip(&[("nested.zip", b"PK\x03\x04")]);
        assert!(extract_subtitle_from_zip(&nested)
            .unwrap_err()
            .contains("nested subtitle archive"));

        let disguised = make_zip(&[("nested.srt", b"PK\x03\x04")]);
        assert!(extract_subtitle_from_zip(&disguised)
            .unwrap_err()
            .contains("nested subtitle archive"));
    }

    #[test]
    fn safe_zip_caps_entries_and_requires_a_subtitle() {
        let names: Vec<String> = (0..=SUBTITLE_ARCHIVE_ENTRIES)
            .map(|index| format!("file-{index}.txt"))
            .collect();
        let entries: Vec<(&str, &[u8])> = names
            .iter()
            .map(|name| (name.as_str(), b"x".as_slice()))
            .collect();
        assert!(extract_subtitle_from_zip(&make_zip(&entries))
            .unwrap_err()
            .contains("too many entries"));

        let empty = make_zip(&[("readme.txt", b"nothing")]);
        assert!(extract_subtitle_from_zip(&empty)
            .unwrap_err()
            .contains("archive is empty"));
    }

    #[test]
    fn safe_zip_extracts_a_supported_subtitle_deterministically() {
        let archive = make_zip(&[("b.srt", b"large subtitle"), ("a.srt", b"large subtitle")]);
        assert_eq!(
            extract_subtitle_from_zip(&archive).unwrap(),
            b"large subtitle"
        );
    }
}

#[tauri::command]
pub async fn sub_download(
    url: String,
    format: Option<String>,
    encoding: Option<String>,
    lang: Option<String>,
) -> Result<String, String> {
    use std::io::Read;
    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(15))
        .gzip(true)
        .build()
        .map_err(|e| format!("client: {}", e))?;
    let mut res = client
        .get(&url)
        .header(
            "User-Agent",
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/120 Safari/537.36",
        )
        .header("Accept", "*/*")
        .send()
        .await
        .map_err(|e| format!("fetch: {}", e))?;
    let used = crate::usage::meter(crate::usage::Kind::Film, res.url().as_str());
    used.head(&res);
    if !res.status().is_success() {
        return Err(format!("status {}", res.status()));
    }
    if res
        .content_length()
        .is_some_and(|size| size > SUBTITLE_NETWORK_LIMIT as u64)
    {
        return Err("subtitle download size limit exceeded".to_string());
    }
    let ct = res
        .headers()
        .get(reqwest::header::CONTENT_TYPE)
        .and_then(|v| v.to_str().ok())
        .map(|s| s.to_lowercase());
    let mut raw = Vec::new();
    while let Some(chunk) = res.chunk().await.map_err(|e| format!("read: {}", e))? {
        used.got(chunk.len());
        if raw.len().saturating_add(chunk.len()) > SUBTITLE_NETWORK_LIMIT {
            return Err("subtitle download size limit exceeded".to_string());
        }
        raw.extend_from_slice(&chunk);
    }
    let was_gzip = raw.len() >= 2 && raw[0] == 0x1f && raw[1] == 0x8b;
    let unpacked: Vec<u8> = if was_gzip {
        let mut decoder = flate2::read::GzDecoder::new(&raw[..]);
        let mut decoded = Vec::with_capacity(raw.len() * 4);
        std::io::Read::take(&mut decoder, SUBTITLE_ARCHIVE_LIMIT + 1)
            .read_to_end(&mut decoded)
            .map_err(|e| format!("gunzip: {}", e))?;
        if decoded.len() as u64 > SUBTITLE_ARCHIVE_LIMIT {
            return Err("subtitle archive inflated size limit exceeded".to_string());
        }
        decoded
    } else {
        raw.to_vec()
    };
    if was_gzip && is_zip_magic(&unpacked) {
        return Err("nested subtitle archive rejected".to_string());
    }
    let unpacked = if is_zip_magic(&unpacked) {
        extract_subtitle_from_zip(&unpacked)?
    } else {
        unpacked
    };
    let (ext, bytes) = prepare_subtitle_download(
        &url,
        ct.as_deref(),
        format.as_deref(),
        encoding.as_deref(),
        lang.as_deref(),
        &unpacked,
    );
    let id = Uuid::new_v4();
    let path = sub_cache_dir().join(format!("{}.{}", id, ext));
    std::fs::write(&path, &bytes).map_err(|e| format!("write: {}", e))?;
    Ok(path.to_string_lossy().to_string())
}

#[tauri::command]
pub async fn mpv_stop(app: AppHandle, state: State<'_, MpvState>) -> Result<(), String> {
    let mut g = state.inner.lock().await;
    if let Some(session) = g.take() {
        #[cfg(target_os = "macos")]
        {
            let (tx, rx) = std::sync::mpsc::sync_channel::<()>(1);
            let _ = app.run_on_main_thread(move || {
                let _ = crate::mpv_render_mac::uninstall();
                let _ = session.mpv.command("quit", &[]);
                drop(session);
                let _ = tx.send(());
            });
            let _ = rx.recv_timeout(std::time::Duration::from_millis(4000));
        }
        #[cfg(windows)]
        end_session(&app, session).await;
    }
    let _ = app;
    Ok(())
}

/// mpv closes its video window from its own thread a moment after it quits. The next session
/// waits for that, or its window could be mistaken for the leftover and hidden.
#[cfg(windows)]
async fn end_session(app: &AppHandle, session: MpvSession) {
    let _ = session.mpv.command("quit", &[]);
    drop(session);
    crate::mpv_window_win::reset();
    for _ in 0..100 {
        if !crate::mpv_window_win::has_video(app) {
            return;
        }
        tokio::time::sleep(Duration::from_millis(20)).await;
    }
    eprintln!("[harbor::mpv] the last video window is still open");
}

#[tauri::command]
pub async fn mpv_restore_media_surface(
    app: AppHandle,
    state: State<'_, MpvState>,
) -> Result<bool, String> {
    #[cfg(windows)]
    if state.embedded().await {
        crate::mpv_window_win::set_visible(&app, true)?;
        return Ok(true);
    }
    let _ = app;
    let _ = state;
    Ok(false)
}

#[cfg(windows)]
fn get_main_hwnd_str(app: &AppHandle) -> Option<String> {
    crate::mpv_window_win::main_hwnd(app).map(|hwnd| hwnd.to_string())
}

#[cfg(not(any(windows, target_os = "macos")))]
fn get_main_hwnd_str(_app: &AppHandle) -> Option<String> {
    None
}

#[cfg(target_os = "macos")]
static MAC_NSVIEW_CACHE: std::sync::OnceLock<i64> = std::sync::OnceLock::new();

#[cfg(target_os = "macos")]
fn get_main_hwnd_str(app: &AppHandle) -> Option<String> {
    if let Some(&v) = MAC_NSVIEW_CACHE.get() {
        if v == 0 {
            return None;
        }
        return Some(v.to_string());
    }
    use std::sync::mpsc;
    let window = app.get_webview_window("main")?;
    let (tx, rx) = mpsc::sync_channel::<i64>(1);
    window
        .with_webview(move |webview| {
            let raw = webview.inner() as *mut std::ffi::c_void as i64;
            let _ = tx.send(raw);
        })
        .ok()?;
    let v = rx.recv_timeout(Duration::from_millis(2000)).ok()?;
    let _ = MAC_NSVIEW_CACHE.set(v);
    eprintln!("[harbor::mpv] mac: captured NSView wid={:#x}", v);
    if v == 0 {
        return None;
    }
    Some(v.to_string())
}

#[cfg(test)]
mod geometry_tests {
    use super::{map_css_geometry, MpvGeometry, NativeMpvRect};

    #[test]
    fn mpv_geometry_maps_a_zoomed_full_viewport_to_the_full_native_surface() {
        let css = MpvGeometry {
            css_left: 0.0,
            css_top: 0.0,
            css_width: 1221.428571,
            css_height: 742.857143,
            css_view_w: 1221.428571,
            css_view_h: 742.857143,
        };

        assert_eq!(
            map_css_geometry(&css, 1710.0, 1040.0),
            NativeMpvRect {
                x: 0.0,
                y: 0.0,
                width: 1710.0,
                height: 1040.0
            }
        );
    }

    #[test]
    fn mpv_geometry_scales_partial_rectangles_on_each_axis() {
        let css = MpvGeometry {
            css_left: 10.0,
            css_top: 20.0,
            css_width: 500.0,
            css_height: 300.0,
            css_view_w: 1000.0,
            css_view_h: 800.0,
        };

        assert_eq!(
            map_css_geometry(&css, 2000.0, 1200.0),
            NativeMpvRect {
                x: 20.0,
                y: 30.0,
                width: 1000.0,
                height: 450.0
            }
        );
    }

    #[test]
    fn mpv_geometry_falls_back_to_the_native_surface_for_invalid_viewports() {
        let css = MpvGeometry {
            css_left: 40.0,
            css_top: 30.0,
            css_width: 500.0,
            css_height: 300.0,
            css_view_w: 0.0,
            css_view_h: f64::NAN,
        };

        assert_eq!(
            map_css_geometry(&css, 1920.0, 1080.0),
            NativeMpvRect {
                x: 0.0,
                y: 0.0,
                width: 1920.0,
                height: 1080.0
            }
        );
    }
}

#[cfg(test)]
mod event_backoff_tests {
    use super::{record_event_poll_success, EventErrorBackoff, MPV_EVENT_MAX_CONSECUTIVE_ERRORS};
    use std::time::Duration;

    #[test]
    fn http_headers_preserve_commas_and_backslashes_in_mpv_string_lists() {
        assert_eq!(
            super::mpv_header_field("Accept-Language", "en-US,en;q=0.9"),
            "Accept-Language: en-US\\,en;q=0.9"
        );
        assert_eq!(
            super::mpv_header_field("X-Path", r"one\two,three"),
            r"X-Path: one\\two\,three"
        );
        assert_eq!(super::mpv_header_field("Accept", "*/*"), "Accept: */*");
    }

    #[test]
    fn event_error_backoff_grows_caps_and_resets() {
        let mut backoff = EventErrorBackoff::default();
        assert_eq!(backoff.next_delay(), Some(Duration::from_millis(40)));
        assert_eq!(backoff.next_delay(), Some(Duration::from_millis(80)));
        assert_eq!(backoff.next_delay(), Some(Duration::from_millis(160)));
        backoff.reset();
        assert_eq!(backoff.next_delay(), Some(Duration::from_millis(40)));
        for _ in 1..MPV_EVENT_MAX_CONSECUTIVE_ERRORS {
            let _ = backoff.next_delay();
        }
        assert_eq!(backoff.next_delay(), None);
    }

    #[test]
    fn successful_empty_poll_resets_consecutive_errors() {
        let mut backoff = EventErrorBackoff::default();
        assert_eq!(backoff.next_delay(), Some(Duration::from_millis(40)));

        record_event_poll_success(&mut backoff);

        assert_eq!(backoff.next_delay(), Some(Duration::from_millis(40)));
    }
}

#[cfg(test)]
mod extra_option_parser_tests {
    use super::parse_extra_option_lines;

    fn start_args(extra: serde_json::Value) -> super::MpvStartArgs {
        let mut base = serde_json::json!({ "url": "https://example.com/video.mkv" });
        base.as_object_mut()
            .unwrap()
            .extend(extra.as_object().unwrap().clone());
        serde_json::from_value(base).unwrap()
    }

    #[test]
    fn log_chunks_follow_whole_lines_and_a_restarted_log() {
        let path = std::env::temp_dir().join(format!("harbor-log-{}", uuid::Uuid::new_v4()));
        std::fs::write(&path, "one\ntwo\nthr").unwrap();
        let first = super::read_log_chunk(&path, None).unwrap();
        assert_eq!((first.text.as_str(), first.next), ("one\ntwo\n", 8));
        std::fs::write(&path, "one\ntwo\nthree\n").unwrap();
        let more = super::read_log_chunk(&path, Some(first.next)).unwrap();
        assert_eq!((more.text.as_str(), more.next), ("three\n", 14));
        std::fs::write(&path, "new\n").unwrap();
        let again = super::read_log_chunk(&path, Some(more.next)).unwrap();
        assert_eq!((again.text.as_str(), again.next), ("new\n", 4));
        std::fs::remove_file(path).unwrap();
    }

    #[test]
    fn disk_cache_off_keeps_ram_only_and_blocks_overrides() {
        use super::{disk_cache_plan, disk_cache_properties, is_disk_cache_option};
        let base = std::env::temp_dir();
        for args in [
            start_args(serde_json::json!({})),
            start_args(serde_json::json!({ "diskCache": false, "diskCacheDir": "W:/cache" })),
            start_args(serde_json::json!({ "diskCache": true, "isLive": true })),
        ] {
            let plan = disk_cache_plan(&args, &base).unwrap();
            assert_eq!(plan, None);
            assert_eq!(
                disk_cache_properties(plan.as_ref()),
                vec![("cache-on-disk", "no".to_string())]
            );
        }
        assert!(is_disk_cache_option("cache-on-disk"));
        assert!(is_disk_cache_option("demuxer-cache-dir"));
    }

    #[test]
    fn disk_cache_on_passes_folder_and_cap() {
        use super::{disk_cache_plan, disk_cache_properties};
        let base = std::env::temp_dir();
        let custom = base.join("harbor-disk-cache-custom");
        let args = start_args(serde_json::json!({
            "diskCache": true,
            "diskCacheDir": custom.to_string_lossy(),
            "diskCacheMaxBytes": 8u64 * 1024 * 1024 * 1024,
        }));
        let plan = disk_cache_plan(&args, &base).unwrap().unwrap();
        assert_eq!(plan.dir, custom.join("harbor-playback-cache"));
        let props = disk_cache_properties(Some(&plan));
        let get = |key: &str| {
            props
                .iter()
                .find(|(k, _)| *k == key)
                .map(|(_, v)| v.clone())
        };
        assert_eq!(get("cache-on-disk").as_deref(), Some("yes"));
        assert_eq!(
            get("demuxer-cache-dir"),
            Some(
                custom
                    .join("harbor-playback-cache")
                    .to_string_lossy()
                    .into_owned()
            )
        );
        let ahead: u64 = get("demuxer-max-bytes").unwrap().parse().unwrap();
        let back: u64 = get("demuxer-max-back-bytes").unwrap().parse().unwrap();
        assert_eq!(ahead + back, 8 * 1024 * 1024 * 1024);
        assert_eq!(props[0].0, "demuxer-cache-dir");

        let default = disk_cache_plan(&start_args(serde_json::json!({ "diskCache": true })), &base)
            .unwrap()
            .unwrap();
        assert_eq!(default.dir, base.join("mpv-cache"));
        let tiny = start_args(serde_json::json!({ "diskCache": true, "diskCacheMaxBytes": 1 }));
        assert_eq!(
            disk_cache_plan(&tiny, &base).unwrap().unwrap().max_bytes,
            512 * 1024 * 1024
        );
        let relative = start_args(serde_json::json!({ "diskCache": true, "diskCacheDir": "rel" }));
        assert!(disk_cache_plan(&relative, &base).is_err());
    }

    #[test]
    fn blocks_disk_cache_overrides_case_insensitively() {
        use super::is_disk_cache_option;
        assert!(is_disk_cache_option("cache-on-disk"));
        assert!(is_disk_cache_option("Cache-Dir"));
        assert!(is_disk_cache_option("demuxer-cache-dir"));
        assert!(!is_disk_cache_option("cache"));
        assert!(!is_disk_cache_option("cache-secs"));
    }

    #[test]
    fn parses_key_equals_value() {
        assert_eq!(
            parse_extra_option_lines("hwdec=auto"),
            vec![("hwdec".to_string(), "auto".to_string())]
        );
    }

    #[test]
    fn parses_key_space_value() {
        assert_eq!(
            parse_extra_option_lines("hwdec auto"),
            vec![("hwdec".to_string(), "auto".to_string())]
        );
    }

    #[test]
    fn parses_bare_key_as_yes() {
        assert_eq!(
            parse_extra_option_lines("keep-open"),
            vec![("keep-open".to_string(), "yes".to_string())]
        );
    }

    #[test]
    fn strips_leading_double_dashes() {
        assert_eq!(
            parse_extra_option_lines("--hwdec=auto"),
            vec![("hwdec".to_string(), "auto".to_string())]
        );
    }

    #[test]
    fn skips_blank_lines_and_comments() {
        assert_eq!(
            parse_extra_option_lines("\n  \n# comment\n// also comment\nhwdec=auto\n"),
            vec![("hwdec".to_string(), "auto".to_string())]
        );
    }

    #[test]
    fn trims_whitespace_around_key_and_value() {
        assert_eq!(
            parse_extra_option_lines("  hwdec  =  auto  "),
            vec![("hwdec".to_string(), "auto".to_string())]
        );
    }

    #[test]
    fn drops_empty_keys() {
        assert_eq!(
            parse_extra_option_lines("--=auto\n=auto\n  =  "),
            Vec::new()
        );
    }

    #[test]
    fn preserves_duplicates_and_order() {
        assert_eq!(
            parse_extra_option_lines("hwdec=auto\nvolume=50\nhwdec=no"),
            vec![
                ("hwdec".to_string(), "auto".to_string()),
                ("volume".to_string(), "50".to_string()),
                ("hwdec".to_string(), "no".to_string()),
            ]
        );
    }
}

#[cfg(test)]
mod script_pre_init_tests {
    use super::{join_init_only_pairs, split_extra_option_pairs};

    #[test]
    fn split_partitions_init_only_keys_and_preserves_order() {
        let (init_only, rest) = split_extra_option_pairs(
            "scripts=C:\\scripts\\hdr-mode.lua\nscript-opts=hdr-mode=peak=1000\nvo=gpu\nload-scripts=yes\n",
        );
        assert_eq!(
            init_only,
            vec![
                (
                    "scripts".to_string(),
                    "C:\\scripts\\hdr-mode.lua".to_string()
                ),
                ("script-opts".to_string(), "hdr-mode=peak=1000".to_string()),
                ("load-scripts".to_string(), "yes".to_string()),
            ]
        );
        assert_eq!(rest, vec![("vo".to_string(), "gpu".to_string())]);
    }

    #[test]
    fn split_is_case_insensitive_and_folds_load_script_into_scripts() {
        let (init_only, rest) = split_extra_option_pairs(
            "Scripts=a.lua\nLOAD-SCRIPT=b.lua\nload-script=c.lua\nscale=bilinear\n",
        );
        assert_eq!(
            init_only,
            vec![
                ("scripts".to_string(), "a.lua".to_string()),
                ("scripts".to_string(), "b.lua".to_string()),
                ("scripts".to_string(), "c.lua".to_string()),
            ]
        );
        assert_eq!(rest, vec![("scale".to_string(), "bilinear".to_string())]);
    }

    #[test]
    fn join_scripts_uses_platform_separator_and_rejects_empty_entries() {
        let (init_only, _) =
            split_extra_option_pairs("scripts=a.lua\nscripts=\nload-script=b.lua\n");
        let joined = join_init_only_pairs(&init_only);
        let sep = if cfg!(windows) { ";" } else { ":" };
        assert_eq!(
            joined,
            vec![("scripts".to_string(), format!("a.lua{sep}b.lua"))]
        );
    }

    #[test]
    fn join_script_opts_uses_comma() {
        let (init_only, _) = split_extra_option_pairs("script-opts=a=1\nscript-opts=b=2\n");
        assert_eq!(
            join_init_only_pairs(&init_only),
            vec![("script-opts".to_string(), "a=1,b=2".to_string())]
        );
    }

    #[test]
    fn join_load_scripts_keeps_last_non_empty_value() {
        let (init_only, _) =
            split_extra_option_pairs("load-scripts=yes\nload-scripts=\nload-scripts=no\n");
        assert_eq!(
            join_init_only_pairs(&init_only),
            vec![("load-scripts".to_string(), "no".to_string())]
        );
    }
}

#[cfg(test)]
mod audio_device_fallback_tests {
    use super::{audio_device_unavailable, AudioDevice};

    fn device(name: &str) -> AudioDevice {
        AudioDevice {
            name: name.to_string(),
            description: "Test output".to_string(),
        }
    }

    #[test]
    fn missing_explicit_output_uses_default() {
        let available = [device("wasapi/new"), device("wasapi/other")];
        assert!(audio_device_unavailable("wasapi/removed", &available));
    }

    #[test]
    fn connected_explicit_output_is_preserved() {
        let available = [device("wasapi/preferred")];
        assert!(!audio_device_unavailable("wasapi/preferred", &available));
    }

    #[test]
    fn default_output_is_never_overridden() {
        let available = [device("wasapi/preferred")];
        assert!(!audio_device_unavailable("auto", &available));
        assert!(!audio_device_unavailable("", &available));
    }

    #[test]
    fn enumeration_failure_does_not_clobber_a_valid_preference() {
        assert!(!audio_device_unavailable("wasapi/preferred", &[]));
    }
}

