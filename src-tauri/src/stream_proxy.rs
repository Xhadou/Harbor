use axum::body::{to_bytes, Body};
use axum::extract::{Path, State};
use axum::http::{HeaderMap, HeaderName, HeaderValue, StatusCode};
use axum::response::{IntoResponse, Redirect, Response};
use axum::routing::get;
use axum::Router;
use futures_util::StreamExt;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::net::{Ipv4Addr, SocketAddr};
use std::sync::Arc;
use std::time::{Duration, Instant};
use tokio::net::TcpListener;
use tokio::sync::{watch, OnceCell, RwLock};
use uuid::Uuid;

use crate::cast_hls::HlsState;
use crate::transcode::{handle_transcode, TranscodeProfile};
#[path = "cast_audio.rs"]
mod cast_audio;
pub(crate) use cast_audio::{AudioCastFormat, AudioCastInput};
use cast_audio::AudioCastState;

#[derive(Clone)]
struct Session {
    url: String,
    audio_url: Option<String>,
    base_url: Option<String>,
    headers: HashMap<String, String>,
    transcode: bool,
    profile: TranscodeProfile,
    burn_sub: Option<(String, String)>,
    prebuffer: Option<watch::Receiver<PrebufferState>>,
    /// Refreshed by every request, so cleanup drops only sessions nobody fetches any more.
    last_used: Instant,
    /// Held by each response still sending this session's data; a stream played for hours is never dropped.
    streaming: Arc<()>,
    usage: crate::usage::Kind,
}

#[derive(Clone)]
enum PrebufferState {
    Loading,
    Ready(Arc<PreparedPrefix>),
    Failed,
}

struct PreparedPrefix {
    bytes: Vec<u8>,
    total_size: u64,
    response_headers: HeaderMap,
}

#[derive(Clone)]
pub struct ProxyState {
    sessions: Arc<RwLock<HashMap<String, Session>>>,
    port: u16,
    client: reqwest::Client,
    hls: HlsState,
    audio: AudioCastState,
    /// Present while only this PC reaches `port`.
    network: Option<Arc<Network>>,
}

#[derive(Serialize)]
pub struct RegisterResult {
    pub session_id: String,
    pub url: String,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RegisterArgs {
    pub url: String,
    #[serde(default)]
    pub audio_url: Option<String>,
    #[serde(default)]
    pub headers: HashMap<String, String>,
    #[serde(default)]
    pub transcode: bool,
    #[serde(default)]
    pub prebuffer_bytes: Option<usize>,
    #[serde(default)]
    pub profile: Option<TranscodeProfile>,
    #[serde(default)]
    pub target_host: Option<String>,
    #[serde(default)]
    pub start_time_sec: Option<f64>,
    #[serde(default)]
    pub burn_sub_path: Option<String>,
    #[serde(default)]
    pub burn_sub_style: Option<String>,
    /// What its data is counted as.
    #[serde(default)]
    pub usage: crate::usage::Kind,
}

/// What a proxy that listens on this PC only needs to open itself to the network later.
struct Network {
    router: Router,
    port: OnceCell<u16>,
}

fn serve(listener: TcpListener, router: Router) {
    tokio::spawn(async move {
        if let Err(e) = axum::serve(listener, router).await {
            eprintln!("[stream-proxy] server error: {}", e);
        }
    });
}

impl ProxyState {
    pub fn placeholder() -> Self {
        ProxyState {
            sessions: Arc::new(RwLock::new(HashMap::new())),
            port: 0,
            client: reqwest::Client::builder()
                .redirect(reqwest::redirect::Policy::none())
                .build()
                .expect("proxy HTTP client"),
            hls: HlsState::new(),
            audio: AudioCastState::default(),
            network: None,
        }
    }

    pub async fn start() -> Result<Self, String> {
        // The first program to listen on the network makes Windows ask about its firewall, so
        // there Harbor keeps to this PC until something is cast.
        Self::start_on(if cfg!(windows) {
            Ipv4Addr::LOCALHOST
        } else {
            Ipv4Addr::UNSPECIFIED
        })
        .await
    }

    pub async fn start_on(address: impl Into<Ipv4Addr>) -> Result<Self, String> {
        let address = address.into();
        let listener = TcpListener::bind(SocketAddr::from((address, 0)))
            .await
            .map_err(|e| format!("bind failed: {}", e))?;
        let port = listener
            .local_addr()
            .map_err(|e| format!("local_addr: {}", e))?
            .port();
        let client = reqwest::Client::builder()
            .redirect(reqwest::redirect::Policy::none())
            .pool_idle_timeout(std::time::Duration::from_secs(60))
            .build()
            .map_err(|e| format!("client build: {}", e))?;
        let hls = HlsState::new();
        let mut state = ProxyState {
            sessions: Arc::new(RwLock::new(HashMap::new())),
            port,
            client,
            hls: hls.clone(),
            audio: AudioCastState::default(),
            network: None,
        };
        let proxy_routes = Router::new()
            .route("/s/{id}", get(handle_stream).head(handle_stream))
            .route(
                "/p/{id}/{*path}",
                get(handle_playlist).head(handle_playlist),
            )
            .route("/health", get(handle_health))
            .with_state(state.clone());
        let app = proxy_routes.merge(crate::cast_hls::router(hls)).merge(state.audio.clone().router());
        if address.is_loopback() {
            state.network = Some(Arc::new(Network {
                router: app.clone(),
                port: OnceCell::new(),
            }));
        }
        serve(listener, app);
        Ok(state)
    }

    /// The port other devices reach, opened the first time one needs it.
    async fn network_port(&self) -> u16 {
        let Some(network) = &self.network else {
            return self.port;
        };
        let opened = network.port.get_or_try_init(|| async {
            let listener = TcpListener::bind(SocketAddr::from((Ipv4Addr::UNSPECIFIED, 0))).await?;
            let port = listener.local_addr()?.port();
            serve(listener, network.router.clone());
            Ok::<u16, std::io::Error>(port)
        });
        match opened.await {
            Ok(port) => *port,
            Err(e) => {
                eprintln!("[stream-proxy] not reachable from the network: {e}");
                self.port
            }
        }
    }

    pub async fn register(&self, args: RegisterArgs) -> RegisterResult {
        let id = Uuid::new_v4().to_string();
        if !args.transcode {
            if let Some((base, last_seg, query)) = split_playlist_url(&args.url) {
                let session = Session {
                    url: args.url.clone(),
                    audio_url: None,
                    base_url: Some(base),
                    headers: args.headers,
                    transcode: false,
                    profile: args.profile.unwrap_or_default(),
                    burn_sub: None,
                    prebuffer: None,
                    last_used: Instant::now(),
                    streaming: Default::default(),
                    usage: args.usage,
                };
                self.sessions.write().await.insert(id.clone(), session);
                let qs = query.map(|q| format!("?{}", q)).unwrap_or_default();
                let url = format!("http://127.0.0.1:{}/p/{}/{}{}", self.port, id, last_seg, qs);
                return RegisterResult {
                    session_id: id,
                    url,
                };
            }
        }
        let prebuffer = if !args.transcode {
            args.prebuffer_bytes
                .filter(|bytes| *bytes > 0)
                .map(|bytes| {
                    start_prebuffer(
                        self.client.clone(),
                        args.url.clone(),
                        args.headers.clone(),
                        bytes,
                        args.usage,
                    )
                })
        } else {
            None
        };
        let session = Session {
            url: args.url.clone(),
            audio_url: args.audio_url,
            base_url: None,
            headers: args.headers,
            transcode: args.transcode,
            profile: args.profile.unwrap_or_default(),
            burn_sub: None,
            prebuffer,
            last_used: Instant::now(),
            streaming: Default::default(),
            usage: args.usage,
        };
        self.sessions.write().await.insert(id.clone(), session);
        let suffix = if args.transcode { ".ts" } else { "" };
        let url = format!("http://127.0.0.1:{}/s/{}{}", self.port, id, suffix);
        RegisterResult {
            session_id: id,
            url,
        }
    }

    pub async fn register_cast(&self, args: RegisterArgs) -> RegisterResult {
        let port = self.network_port().await;
        let id = Uuid::new_v4().to_string();
        let host = args
            .target_host
            .as_deref()
            .and_then(reachable_ip_for)
            .or_else(lan_ip)
            .unwrap_or_else(|| "127.0.0.1".to_string());
        let burn_sub = args
            .burn_sub_path
            .clone()
            .map(|path| (path, args.burn_sub_style.clone().unwrap_or_default()));
        if args.transcode {
            let seek = args.start_time_sec.unwrap_or(0.0).max(0.0);
            match self
                .hls
                .register_with_seek(
                    args.url.clone(),
                    args.headers.clone(),
                    seek,
                    burn_sub.clone(),
                )
                .await
            {
                Ok(hid) => {
                    let url = format!("http://{}:{}/cast/hls/{}/master.m3u8", host, port, hid);
                    eprintln!(
                        "[harbor::proxy] cast HLS session: {} (seek={:.1}s)",
                        url, seek
                    );
                    return RegisterResult {
                        session_id: hid,
                        url,
                    };
                }
                Err(e) => {
                    eprintln!("[harbor::proxy] HLS register failed ({}); falling back to direct transcode", e);
                }
            }
        }
        let playlist_parts = if args.transcode {
            None
        } else {
            split_playlist_url(&args.url)
        };
        if let Some((base, last_seg, query)) = playlist_parts {
            let session = Session {
                url: args.url.clone(),
                audio_url: None,
                base_url: Some(base),
                headers: args.headers,
                transcode: false,
                profile: args.profile.unwrap_or_default(),
                burn_sub: None,
                prebuffer: None,
                last_used: Instant::now(),
                streaming: Default::default(),
                usage: args.usage,
            };
            self.sessions.write().await.insert(id.clone(), session);
            let qs = query.map(|q| format!("?{}", q)).unwrap_or_default();
            let url = format!("http://{}:{}/p/{}/{}{}", host, port, id, last_seg, qs);
            return RegisterResult {
                session_id: id,
                url,
            };
        }
        let session = Session {
            url: args.url.clone(),
            audio_url: args.audio_url,
            base_url: None,
            headers: args.headers,
            transcode: args.transcode,
            profile: args.profile.unwrap_or_default(),
            burn_sub,
            prebuffer: None,
            last_used: Instant::now(),
            streaming: Default::default(),
            usage: args.usage,
        };
        self.sessions.write().await.insert(id.clone(), session);
        let suffix = if args.transcode { ".ts" } else { "" };
        let url = format!("http://{}:{}/s/{}{}", host, port, id, suffix);
        RegisterResult {
            session_id: id,
            url,
        }
    }

    /// The session a request asks for, marked as used so cleanup leaves it alone.
    async fn touch_session(&self, id: &str) -> Option<Session> {
        let mut map = self.sessions.write().await;
        let session = map.get_mut(id)?;
        session.last_used = Instant::now();
        Some(session.clone())
    }

    pub async fn unregister(&self, session_id: &str) {
        self.sessions.write().await.remove(session_id);
    }

    pub(crate) async fn register_audio_cast(&self, input: AudioCastInput) -> Result<RegisterResult, String> {
        let host = reachable_ip_for(&input.target_host).or_else(lan_ip)
            .ok_or("No network route to the speaker")?;
        if self.port == 0 { return Err("Speaker audio server is not ready".into()); }
        let session_id = self.audio.register(input).await?;
        let url = format!("http://{host}:{}/cast/audio/{session_id}", self.network_port().await);
        Ok(RegisterResult { session_id, url })
    }

    pub(crate) async fn audio_cast_input(&self, id: &str) -> Option<AudioCastInput> {
        self.audio.input(id).await
    }

    pub async fn stop_hls_session(&self, session_id: &str) -> bool {
        if session_id.starts_with("audio-") { return self.audio.stop(session_id).await; }
        self.hls.stop_session(session_id).await
    }

    /// What of a converted stream a receiver can still be sent to, in the stream's own seconds.
    pub(crate) async fn hls_window(&self, session_id: &str) -> Option<(f64, f64)> {
        self.hls.window(session_id).await
    }

    pub async fn stop_all_hls(&self) -> usize {
        self.audio.stop_all().await;
        self.hls.stop_all().await
    }

    pub async fn gc_idle(&self) -> usize {
        const HLS_IDLE: Duration = Duration::from_secs(5 * 60);
        let now = Instant::now();
        let mut removed = {
            let mut map = self.sessions.write().await;
            let stale: Vec<String> = map
                .iter()
                .filter(|(_, s)| session_expired(s, now))
                .map(|(k, _)| k.clone())
                .collect();
            for k in &stale {
                map.remove(k);
            }
            stale.len()
        };
        removed += self.hls.evict_idle(HLS_IDLE).await;
        removed += self.audio.gc().await;
        removed
    }
}

const PROXY_MAX_AGE: Duration = Duration::from_secs(3 * 60 * 60);

/// A relayed stream expires three hours after its last request and send.
fn session_expired(session: &Session, now: Instant) -> bool {
    Arc::strong_count(&session.streaming) == 1
        && now.duration_since(session.last_used) > PROXY_MAX_AGE
}

/// Keeps `session` alive for as long as `response` is still sending its body.
fn hold_while_streaming(session: &Session, response: Response) -> Response {
    let guard = session.streaming.clone();
    let (parts, body) = response.into_parts();
    let body = body.into_data_stream().map(move |chunk| {
        let _streaming = &guard;
        chunk
    });
    Response::from_parts(parts, Body::from_stream(body))
}

pub(crate) fn shutdown(app: &crate::host::AppHandle) {
    use crate::host::Manager;

    let state = app.state::<ProxyState>().inner().clone();
    crate::host::async_runtime::block_on(async move {
        state.stop_all_hls().await;
    });
}

pub(crate) fn lan_ip() -> Option<String> {
    let socket = std::net::UdpSocket::bind("0.0.0.0:0").ok()?;
    socket.connect("8.8.8.8:80").ok()?;
    let addr = socket.local_addr().ok()?;
    let ip = addr.ip();
    if ip.is_unspecified() || ip.is_loopback() {
        return None;
    }
    Some(ip.to_string())
}

/// Find the local interface IP that the OS would use to reach `target_host`.
/// Used so the URL we hand a cast device is on the same subnet as the device,
/// not the Tailscale/VPN interface that `lan_ip()` might pick up.
pub(crate) fn reachable_ip_for(target_host: &str) -> Option<String> {
    let socket = std::net::UdpSocket::bind("0.0.0.0:0").ok()?;
    socket.connect((target_host, 1u16)).ok()?;
    let addr = socket.local_addr().ok()?;
    let ip = addr.ip();
    if ip.is_unspecified() || ip.is_loopback() {
        return None;
    }
    Some(ip.to_string())
}

async fn handle_health() -> &'static str {
    "ok"
}

fn split_playlist_url(url: &str) -> Option<(String, String, Option<String>)> {
    let (path_part, query) = match url.split_once('?') {
        Some((p, q)) => (p, Some(q.to_string())),
        None => (url, None),
    };
    let scheme_end = path_part.find("://")? + 3;
    let host_end = scheme_end + path_part[scheme_end..].find('/')?;
    let last_slash = path_part[host_end..].rfind('/').map(|i| i + host_end)?;
    let last_seg = &path_part[last_slash + 1..];
    if !last_seg.to_lowercase().ends_with(".m3u8") {
        return None;
    }
    let base = path_part[..last_slash].to_string();
    Some((base, last_seg.to_string(), query))
}

/** A manifest is a few kB, and only a text answer is ever buffered. */
const MANIFEST_PROBE_MAX: usize = 4 * 1024 * 1024;

/** Where a url's references are relative to, and the segment it names. Unlike [split_playlist_url]
 * this asks nothing of that segment: it is only used on an answer already known to be a manifest. */
fn playlist_parts(url: &str) -> Option<(String, String, Option<String>)> {
    let (path_part, query) = match url.split_once('?') {
        Some((p, q)) => (p, Some(q.to_string())),
        None => (url, None),
    };
    let scheme_end = path_part.find("://")? + 3;
    let host_end = scheme_end + path_part[scheme_end..].find('/')?;
    let last_slash = path_part[host_end..].rfind('/').map(|i| i + host_end)?;
    let last_seg = &path_part[last_slash + 1..];
    if last_seg.is_empty() {
        return None;
    }
    Some((path_part[..last_slash].to_string(), last_seg.to_string(), query))
}

/** True when a request names the manifest itself rather than something it refers to.
 *
 * A manifest whose url does not end in `.m3u8` is still served through the playlist route, and a
 * playlist is only read as HLS when its url or its content type says so. Everything else the
 * manifest names is left alone: segments are not manifests. */
fn names_the_manifest(session_url: &str, rest: &str) -> bool {
    playlist_parts(session_url)
        .map(|(_, last, _)| last == rest)
        .unwrap_or(false)
}

/** Serves a manifest from the playlist route when its url did not say it was one.
 *
 * Such a session was registered as a plain stream, and served as it stands its references resolve
 * against this proxy rather than the upstream, so playback stops at the first entry. */
async fn manifest_route(
    state: &ProxyState,
    session: &Session,
    id: &str,
    response: Response,
) -> Response {
    let Some((base, last, query)) = playlist_parts(&session.url) else {
        return response;
    };
    let qs = query.map(|q| format!("?{}", q)).unwrap_or_default();
    let route = || Redirect::temporary(&format!("/p/{}/{}{}", id, last, qs)).into_response();

    // Known to be a manifest already, so send it on rather than hand back the raw body.
    if session.base_url.is_some() {
        return route();
    }
    if response.status() != StatusCode::OK {
        return response;
    }
    let kind = response
        .headers()
        .get("content-type")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("")
        .to_lowercase();
    let declared = kind.contains("mpegurl");
    if !declared && !kind.starts_with("text/plain") {
        return response;
    }

    let (mut parts, body) = response.into_parts();
    let stated = parts
        .headers
        .get("content-length")
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.parse::<usize>().ok());
    if stated.map(|n| n > MANIFEST_PROBE_MAX).unwrap_or(false) {
        return Response::from_parts(parts, body);
    }
    let bytes = match to_bytes(body, MANIFEST_PROBE_MAX).await {
        Ok(bytes) => bytes,
        Err(_) => return (StatusCode::BAD_GATEWAY, "answer could not be read").into_response(),
    };
    // A manifest and an ordinary text answer both arrive as `text/plain`; the first line tells.
    if !declared {
        let head = String::from_utf8_lossy(&bytes[..bytes.len().min(1024)]);
        if !head.trim_start().starts_with("#EXTM3U") {
            // The read bytes are the body, so the stated length is replaced: it came from an
            // upstream that may have been compressed, and this is the decoded length.
            if let Ok(len) = HeaderValue::from_str(&bytes.len().to_string()) {
                parts.headers.insert("content-length", len);
            }
            return Response::from_parts(parts, Body::from(bytes));
        }
    }

    // Give the session the base its references are relative to, then send the client there.
    if let Some(held) = state.sessions.write().await.get_mut(id) {
        held.base_url = Some(base);
    }
    route()
}

fn guess_ct_from_url(url: &str) -> &'static str {
    let lower = url.split('?').next().unwrap_or(url).to_lowercase();
    if lower.ends_with(".mp4") || lower.ends_with(".m4v") {
        return "video/mp4";
    }
    if lower.ends_with(".mkv") {
        return "video/x-matroska";
    }
    if lower.ends_with(".webm") {
        return "video/webm";
    }
    if lower.ends_with(".m3u8") {
        return "application/vnd.apple.mpegurl";
    }
    if lower.ends_with(".mpd") {
        return "application/dash+xml";
    }
    if lower.ends_with(".ts") {
        return "video/mp2t";
    }
    "video/mp4"
}

const PREBUFFER_MIN_BYTES: usize = 256 * 1024;
const PREBUFFER_MAX_BYTES: usize = 2 * 1024 * 1024;
const PREBUFFER_TIMEOUT: Duration = Duration::from_millis(2500);

fn start_prebuffer(
    client: reqwest::Client,
    url: String,
    headers: HashMap<String, String>,
    requested_bytes: usize,
    usage: crate::usage::Kind,
) -> watch::Receiver<PrebufferState> {
    let (tx, rx) = watch::channel(PrebufferState::Loading);
    let byte_limit = requested_bytes.clamp(PREBUFFER_MIN_BYTES, PREBUFFER_MAX_BYTES);
    tokio::spawn(async move {
        let state = match fetch_prebuffer_prefix(client, &url, &headers, byte_limit, usage).await {
            Ok(prefix) => {
                eprintln!(
                    "[harbor::proxy] playback prefix ready bytes={} total={}",
                    prefix.bytes.len(),
                    prefix.total_size
                );
                PrebufferState::Ready(Arc::new(prefix))
            }
            Err(reason) => {
                eprintln!("[harbor::proxy] playback prefix unavailable reason={reason}");
                PrebufferState::Failed
            }
        };
        tx.send_replace(state);
    });
    rx
}

async fn fetch_prebuffer_prefix(
    client: reqwest::Client,
    url: &str,
    headers: &HashMap<String, String>,
    byte_limit: usize,
    usage: crate::usage::Kind,
) -> Result<PreparedPrefix, &'static str> {
    let mut req = client
        .get(url)
        .timeout(PREBUFFER_TIMEOUT)
        .header("range", format!("bytes=0-{}", byte_limit - 1));
    for (key, value) in headers {
        if key.eq_ignore_ascii_case("accept-encoding") || key.eq_ignore_ascii_case("range") {
            continue;
        }
        req = req.header(key, value);
    }
    let upstream = crate::http_redirect::send_get(&client, req, url).await?;
    let used = crate::usage::meter(usage, upstream.url().as_str());
    used.head(&upstream);
    let status = upstream.status();
    if status != StatusCode::PARTIAL_CONTENT {
        return Err("range");
    }
    let total_size = upstream
        .headers()
        .get("content-range")
        .and_then(|value| value.to_str().ok())
        .and_then(content_range_total)
        .ok_or("size")?;
    if total_size == 0 {
        return Err("empty");
    }

    let mut response_headers = HeaderMap::new();
    for name in ["content-type", "etag", "last-modified", "cache-control"] {
        if let Some(value) = upstream.headers().get(name) {
            if let (Ok(name), Ok(value)) = (
                HeaderName::try_from(name),
                HeaderValue::from_bytes(value.as_bytes()),
            ) {
                response_headers.insert(name, value);
            }
        }
    }

    let total_capacity = usize::try_from(total_size).unwrap_or(usize::MAX);
    let mut bytes = Vec::with_capacity(byte_limit.min(total_capacity));
    let mut stream = upstream.bytes_stream();
    while bytes.len() < byte_limit {
        let Some(chunk) = stream.next().await else {
            break;
        };
        let chunk = chunk.map_err(|_| "body")?;
        used.got(chunk.len());
        let remaining = byte_limit - bytes.len();
        bytes.extend_from_slice(&chunk[..chunk.len().min(remaining)]);
    }
    if bytes.is_empty() {
        return Err("empty");
    }
    Ok(PreparedPrefix {
        bytes,
        total_size,
        response_headers,
    })
}

fn content_range_total(value: &str) -> Option<u64> {
    let range = value.trim().strip_prefix("bytes ")?;
    let (bounds, total) = range.split_once('/')?;
    let (start, _) = bounds.split_once('-')?;
    if start != "0" {
        return None;
    }
    total.parse::<u64>().ok()
}

fn requested_prefix_len(headers: &HeaderMap, available: usize, total_size: u64) -> Option<usize> {
    let value = headers.get("range")?.to_str().ok()?.trim();
    let value = value.strip_prefix("bytes=")?;
    if value.contains(',') {
        return None;
    }
    let (start, end) = value.split_once('-')?;
    if start != "0" {
        return None;
    }
    let requested = if end.is_empty() {
        available
    } else {
        end.parse::<usize>().ok()?.saturating_add(1)
    };
    let representation_len = usize::try_from(total_size).unwrap_or(usize::MAX);
    let requested = requested.min(representation_len);
    (requested > 0 && requested <= available).then_some(requested)
}

fn prepared_prefix_response(session: &Session, headers: &HeaderMap) -> Option<Response> {
    let receiver = session.prebuffer.as_ref()?;
    // Prebuffering is an opportunistic fast path. The real player request must
    // never wait for it: if the prefix is not already complete, immediately
    // forward upstream below and let mpv own startup.
    let prepared = match receiver.borrow().clone() {
        PrebufferState::Ready(prefix) => prefix,
        PrebufferState::Loading | PrebufferState::Failed => return None,
    };
    let len = requested_prefix_len(headers, prepared.bytes.len(), prepared.total_size)?;
    let mut response_headers = prepared.response_headers.clone();
    response_headers.insert(
        HeaderName::from_static("content-length"),
        HeaderValue::from_str(&len.to_string()).ok()?,
    );
    response_headers.insert(
        HeaderName::from_static("content-range"),
        HeaderValue::from_str(&format!("bytes 0-{}/{}", len - 1, prepared.total_size)).ok()?,
    );
    response_headers.insert(
        HeaderName::from_static("accept-ranges"),
        HeaderValue::from_static("bytes"),
    );
    response_headers.insert(
        HeaderName::from_static("access-control-allow-origin"),
        HeaderValue::from_static("*"),
    );
    response_headers.insert(
        HeaderName::from_static("access-control-expose-headers"),
        HeaderValue::from_static("Content-Length, Content-Range"),
    );
    let mut response = Response::builder().status(StatusCode::PARTIAL_CONTENT);
    if let Some(out_headers) = response.headers_mut() {
        out_headers.extend(response_headers);
    }
    response
        .body(Body::from(prepared.bytes[..len].to_vec()))
        .ok()
}

async fn handle_stream(
    State(state): State<ProxyState>,
    Path(id_with_ext): Path<String>,
    headers: HeaderMap,
) -> Response {
    let id = id_with_ext.trim_end_matches(".ts").to_string();
    let ua = headers
        .get("user-agent")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("(no-ua)");
    let range = headers
        .get("range")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("(no-range)");
    eprintln!("[harbor::proxy] req id={id} ua={ua} range={range}");
    let Some(session) = state.touch_session(&id).await else {
        return (StatusCode::NOT_FOUND, "session not found").into_response();
    };

    if session.transcode {
        let response = handle_transcode(
            &session.url,
            session.audio_url.as_deref(),
            &session.headers,
            &session.profile,
            session.burn_sub.as_ref(),
        )
        .await;
        let response = count_remux(&session, response);
        return hold_while_streaming(&session, response);
    }

    if let Some(response) = prepared_prefix_response(&session, &headers) {
        eprintln!("[harbor::proxy] served playback prefix id={id}");
        return response;
    }

    let response = forward_upstream(&state, &session, &session.url, &headers, false).await;
    let response = manifest_route(&state, &session, &id, response).await;
    hold_while_streaming(&session, response)
}

/// ffmpeg reads a trailer itself and says nothing of how much. It only wraps the picture anew,
/// so what it passes on is what came, give or take the sound. A conversion that makes a new
/// picture says nothing about its source and isn't counted.
fn count_remux(session: &Session, response: Response) -> Response {
    if !session.profile.fragmented_mp4 {
        return response;
    }
    let used = crate::usage::meter(session.usage, &session.url);
    let (head, body) = response.into_parts();
    let body = body.into_data_stream().inspect(move |chunk| {
        if let Ok(chunk) = chunk {
            used.got(chunk.len());
        }
    });
    Response::from_parts(head, Body::from_stream(body))
}

async fn handle_playlist(
    State(state): State<ProxyState>,
    Path((id, rest)): Path<(String, String)>,
    headers: HeaderMap,
    uri: axum::http::Uri,
) -> Response {
    let ua = headers
        .get("user-agent")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("(no-ua)");
    let range = headers
        .get("range")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("(no-range)");
    eprintln!("[harbor::proxy] playlist req id={id} path={rest} ua={ua} range={range}");
    let Some(session) = state.touch_session(&id).await else {
        return (StatusCode::NOT_FOUND, "session not found").into_response();
    };
    let base = match session.base_url.as_deref() {
        Some(b) => b,
        None => return (StatusCode::NOT_FOUND, "not a playlist session").into_response(),
    };
    let qs = uri.query().map(|q| format!("?{}", q)).unwrap_or_default();
    let upstream_url = format!("{}/{}{}", base, rest, qs);
    let is_manifest = names_the_manifest(&session.url, &rest);
    forward_upstream(&state, &session, &upstream_url, &headers, is_manifest).await
}

async fn forward_upstream(
    state: &ProxyState,
    session: &Session,
    upstream_url: &str,
    headers: &HeaderMap,
    is_manifest: bool,
) -> Response {
    let mut req = state.client.get(upstream_url);
    let session_keys: std::collections::HashSet<String> =
        session.headers.keys().map(|k| k.to_lowercase()).collect();
    // NOTE: do NOT forward `accept-encoding` — reqwest manages compression
    // itself and rejects manual setting of this header (the noisy warning we
    // were seeing). The client gets the upstream encoding handled.
    for forward in [
        "range",
        "accept",
        "user-agent",
        "referer",
        "origin",
        "if-range",
        "if-none-match",
        "if-modified-since",
    ] {
        if session_keys.contains(forward) {
            continue;
        }
        if let Some(val) = headers.get(forward) {
            req = req.header(forward, val);
        }
    }
    for (k, v) in &session.headers {
        if k.to_lowercase() == "accept-encoding" {
            continue;
        }
        req = req.header(k, v);
    }

    let upstream = match crate::http_redirect::send_get(&state.client, req, &session.url).await {
        Ok(r) => r,
        Err(e) => {
            return (StatusCode::BAD_GATEWAY, format!("upstream error: {}", e)).into_response();
        }
    };

    let used = crate::usage::meter(session.usage, upstream.url().as_str());
    used.head(&upstream);
    let status =
        StatusCode::from_u16(upstream.status().as_u16()).unwrap_or(StatusCode::BAD_GATEWAY);
    let upstream_ct = upstream
        .headers()
        .get("content-type")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("(none)")
        .to_string();
    let upstream_cr = upstream
        .headers()
        .get("content-range")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("(none)")
        .to_string();
    let upstream_cl = upstream
        .headers()
        .get("content-length")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("(none)")
        .to_string();
    eprintln!(
        "[harbor::proxy] upstream status={} ct={} content-range={} content-length={}",
        status, upstream_ct, upstream_cr, upstream_cl
    );
    let mut response_headers = HeaderMap::new();
    for forward in [
        "content-type",
        "content-length",
        "content-range",
        "accept-ranges",
        "etag",
        "last-modified",
        "cache-control",
    ] {
        if let Some(val) = upstream.headers().get(forward) {
            if let (Ok(name), Ok(value)) = (
                HeaderName::try_from(forward),
                HeaderValue::from_bytes(val.as_bytes()),
            ) {
                response_headers.insert(name, value);
            }
        }
    }
    // Cast receivers reject `application/octet-stream` for video — force-set
    // a reasonable video MIME if the upstream is unhelpful. The URL extension
    // is the best hint we have.
    let needs_ct_override = response_headers
        .get("content-type")
        .and_then(|v| v.to_str().ok())
        .map(|ct| ct.starts_with("application/octet-stream") || ct.starts_with("binary/"))
        .unwrap_or(true);
    if needs_ct_override {
        let ct = guess_ct_from_url(upstream_url);
        if let Ok(value) = HeaderValue::from_str(ct) {
            response_headers.insert(HeaderName::from_static("content-type"), value);
            eprintln!("[harbor::proxy] forced content-type={ct} (upstream was {upstream_ct})");
        }
    }
    if response_headers.get("accept-ranges").is_none() {
        response_headers.insert(
            HeaderName::from_static("accept-ranges"),
            HeaderValue::from_static("bytes"),
        );
    }
    response_headers.insert(
        HeaderName::from_static("access-control-allow-origin"),
        HeaderValue::from_static("*"),
    );
    response_headers.insert(
        HeaderName::from_static("access-control-allow-headers"),
        HeaderValue::from_static("Content-Type, Accept-Encoding, Range"),
    );
    response_headers.insert(
        HeaderName::from_static("access-control-expose-headers"),
        HeaderValue::from_static("Content-Length, Content-Range"),
    );

    let body_ct = response_headers
        .get("content-type")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("")
        .to_lowercase();
    let is_m3u8 = is_manifest
        || body_ct.contains("mpegurl")
        || upstream_url
            .split('?')
            .next()
            .unwrap_or("")
            .to_lowercase()
            .ends_with(".m3u8");

    if is_m3u8 {
        response_headers.insert(
            HeaderName::from_static("cache-control"),
            HeaderValue::from_static("no-cache"),
        );
        response_headers.insert(
            HeaderName::from_static("content-type"),
            HeaderValue::from_static("application/x-mpegURL"),
        );
        let original = match upstream.bytes().await {
            Ok(b) => b,
            Err(e) => {
                return (StatusCode::BAD_GATEWAY, format!("body read: {}", e)).into_response();
            }
        };
        used.got(original.len());
        let rewritten = inject_hls_codecs(std::str::from_utf8(&original).unwrap_or(""));
        let bytes = rewritten.into_bytes();
        response_headers.remove("content-length");
        response_headers.insert(
            HeaderName::from_static("content-length"),
            HeaderValue::from_str(&bytes.len().to_string()).unwrap(),
        );
        let mut resp = Response::builder().status(status);
        if let Some(h) = resp.headers_mut() {
            h.extend(response_headers);
        }
        return resp.body(Body::from(bytes)).unwrap_or_else(|_| {
            (StatusCode::INTERNAL_SERVER_ERROR, "response build failed").into_response()
        });
    }

    let stream = upstream.bytes_stream().inspect(move |chunk| {
        if let Ok(chunk) = chunk {
            used.got(chunk.len());
        }
    });
    let body = Body::from_stream(stream);
    let mut resp = Response::builder().status(status);
    if let Some(h) = resp.headers_mut() {
        h.extend(response_headers);
    }
    resp.body(body).unwrap_or_else(|_| {
        (StatusCode::INTERNAL_SERVER_ERROR, "response build failed").into_response()
    })
}

fn inject_hls_codecs(body: &str) -> String {
    const CODECS: &str = "avc1.640029,mp4a.40.2";
    let mut out = String::with_capacity(body.len() + 64);
    for line in body.split_inclusive('\n') {
        if line.starts_with("#EXT-X-STREAM-INF:") && !line.contains("CODECS=") {
            let (tag, rest) = line.split_at("#EXT-X-STREAM-INF:".len());
            out.push_str(tag);
            out.push_str("CODECS=\"");
            out.push_str(CODECS);
            out.push_str("\",");
            out.push_str(rest);
        } else {
            out.push_str(line);
        }
    }
    out
}

#[crate::host::command]
pub async fn proxy_register(
    args: RegisterArgs,
    state: crate::host::State<'_, ProxyState>,
) -> Result<RegisterResult, String> {
    Ok(state.register(args).await)
}

#[crate::host::command]
pub async fn proxy_unregister(
    session_id: String,
    state: crate::host::State<'_, ProxyState>,
) -> Result<(), String> {
    state.unregister(&session_id).await;
    Ok(())
}

#[crate::host::command]
pub async fn proxy_gc_idle(state: crate::host::State<'_, ProxyState>) -> Result<usize, String> {
    Ok(state.gc_idle().await)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn a_proxy_started_for_this_pc_opens_the_network_when_first_casting() {
        let proxy = ProxyState::start_on(Ipv4Addr::LOCALHOST).await.unwrap();
        let network = proxy.network.clone().unwrap();
        let args = |url: &str| -> RegisterArgs {
            serde_json::from_value(serde_json::json!({ "url": url })).unwrap()
        };
        let own = proxy.register(args("https://example.com/a.mp4")).await;
        assert!(own.url.starts_with(&format!("http://127.0.0.1:{}/", proxy.port)));
        assert!(network.port.get().is_none(), "playing here opens nothing");

        let cast = proxy.register_cast(args("https://example.com/a.mp4")).await;
        let port = *network.port.get().expect("casting opens a port");
        assert_ne!(port, proxy.port);
        assert!(cast.url.contains(&format!(":{port}/s/")));
        for port in [port, proxy.port] {
            let health = reqwest::get(format!("http://127.0.0.1:{port}/health")).await.unwrap();
            assert_eq!(health.text().await.unwrap(), "ok");
        }
        proxy.register_cast(args("https://example.com/b.mp4")).await;
        assert_eq!(network.port.get(), Some(&port), "one port for all casts");
    }

    #[tokio::test]
    async fn a_proxy_already_on_the_network_opens_nothing_more() {
        let proxy = ProxyState::start_on(Ipv4Addr::UNSPECIFIED).await.unwrap();
        assert!(proxy.network.is_none());
        assert_eq!(proxy.network_port().await, proxy.port);
    }

    #[test]
    fn register_args_accept_a_separate_audio_url() {
        let args: RegisterArgs = serde_json::from_value(serde_json::json!({
            "url": "https://media.example/video.m3u8",
            "audioUrl": "https://media.example/audio.m3u8",
            "headers": {},
            "transcode": true
        }))
        .unwrap();
        assert_eq!(
            args.audio_url.as_deref(),
            Some("https://media.example/audio.m3u8")
        );
        assert!(args.transcode);
    }

    #[tokio::test]
    #[allow(clippy::await_holding_lock)]
    async fn what_is_fetched_ahead_counts_as_what_it_is_for() {
        use crate::usage::{tests as usage, Kind};
        let _turn = usage::TURN.lock().unwrap_or_else(|e| e.into_inner());
        crate::usage::take();
        let mut answer = b"HTTP/1.1 206 Partial Content\r\nContent-Range: bytes 0-49999/900000\r\nContent-Length: 50000\r\n\r\n".to_vec();
        answer.extend(vec![7; 50_000]);
        let url = usage::answers(answer);
        let prefix = fetch_prebuffer_prefix(
            reqwest::Client::new(),
            &url,
            &HashMap::new(),
            50_000,
            Kind::Live,
        )
        .await;
        assert_eq!(prefix.map(|p| p.bytes.len()), Ok(50_000));
        let came = usage::received(Kind::Live, None);
        assert!((50_000..50_200).contains(&came), "{came}");
    }

    #[test]
    fn parses_only_zero_based_content_ranges() {
        assert_eq!(content_range_total("bytes 0-1023/4096"), Some(4096));
        assert_eq!(content_range_total("bytes 1-1023/4096"), None);
        assert_eq!(content_range_total("bytes */4096"), None);
    }

    #[test]
    fn serves_only_ranges_fully_covered_by_the_prefix() {
        let mut headers = HeaderMap::new();
        headers.insert("range", HeaderValue::from_static("bytes=0-1"));
        assert_eq!(requested_prefix_len(&headers, 1024, 4096), Some(2));
        headers.insert("range", HeaderValue::from_static("bytes=0-2047"));
        assert_eq!(requested_prefix_len(&headers, 1024, 4096), None);
        headers.insert("range", HeaderValue::from_static("bytes=20-40"));
        assert_eq!(requested_prefix_len(&headers, 1024, 4096), None);
    }

    #[test]
    fn serves_the_manifest_itself_as_a_manifest() {
        let hidden = "https://pervl9.xtremestream.xyz/cdn/xs1.php?token=abc";
        assert!(names_the_manifest(hidden, "xs1.php"));
        assert!(!names_the_manifest(hidden, "1080243.html"));
        assert!(!names_the_manifest(hidden, "other.php"));

        let declared = "https://host.tld/a/master.m3u8";
        assert!(names_the_manifest(declared, "master.m3u8"));
        assert!(!names_the_manifest(declared, "seg1.ts"));

        assert!(!names_the_manifest("https://host.tld", "anything"));
    }
}
