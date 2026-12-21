//! Drives the engine through its C interface, as Swift does. One engine per test process, kept
//! to itself: loopback only, its own directories and its own TMPDIR.
#![allow(dead_code)]

pub mod chromecast;
pub mod seed;

use std::collections::HashMap;
use std::ffi::{c_char, c_void, CStr, CString};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::{mpsc, Mutex, OnceLock};
use std::time::{Duration, Instant};

use harbor_engine::*;
use serde_json::{json, Value};

type Answer = Result<Value, String>;

static WAITING: Mutex<Option<HashMap<u64, mpsc::Sender<Answer>>>> = Mutex::new(None);
static EVENTS: Mutex<Vec<(String, Value)>> = Mutex::new(Vec::new());
static NEXT: AtomicU64 = AtomicU64::new(1);

unsafe extern "C" fn on_reply(_: *mut c_void, id: u64, ok: bool, json: *const c_char) {
    let json: Value = serde_json::from_slice(CStr::from_ptr(json).to_bytes()).unwrap();
    let answer = if ok {
        Ok(json)
    } else {
        Err(json.as_str().unwrap().to_string())
    };
    if let Some(waiting) = WAITING.lock().unwrap().as_mut().and_then(|w| w.remove(&id)) {
        let _ = waiting.send(answer);
    }
}

unsafe extern "C" fn on_event(_: *mut c_void, name: *const c_char, json: *const c_char) {
    let name = CStr::from_ptr(name).to_str().unwrap().to_string();
    let json = serde_json::from_slice(CStr::from_ptr(json).to_bytes()).unwrap();
    EVENTS.lock().unwrap().push((name, json));
}

pub fn start(config: &Value) -> Result<(), String> {
    let config = CString::new(config.to_string()).unwrap();
    unsafe {
        let error = harbor_engine_start(config.as_ptr(), on_reply, on_event, std::ptr::null_mut());
        if error.is_null() {
            return Ok(());
        }
        let text = CStr::from_ptr(error).to_str().unwrap().to_string();
        harbor_engine_free_string(error);
        Err(text)
    }
}

fn wait_for(send: impl FnOnce(u64) -> bool) -> (u64, mpsc::Receiver<Answer>, bool) {
    let id = NEXT.fetch_add(1, Ordering::SeqCst);
    let (tx, rx) = mpsc::channel();
    WAITING
        .lock()
        .unwrap()
        .get_or_insert_default()
        .insert(id, tx);
    let sent = send(id);
    (id, rx, sent)
}

/// Starts a call without waiting for it.
pub fn begin(method: &str, args: Value) -> mpsc::Receiver<Answer> {
    let (method, args) = (
        CString::new(method).unwrap(),
        CString::new(args.to_string()).unwrap(),
    );
    let (_, rx, sent) =
        wait_for(|id| unsafe { harbor_engine_call(id, method.as_ptr(), args.as_ptr()) });
    assert!(sent, "the engine is running");
    rx
}

pub fn call(method: &str, args: Value) -> Answer {
    begin(method, args)
        .recv_timeout(Duration::from_secs(60))
        .unwrap_or_else(|_| panic!("{method} was not answered"))
}

pub fn stop() -> bool {
    let (_, rx, sent) = wait_for(|id| harbor_engine_stop(id));
    if sent {
        rx.recv_timeout(Duration::from_secs(20))
            .expect("stop is answered")
            .unwrap();
    }
    sent
}

pub fn events(name: &str) -> Vec<Value> {
    let events = EVENTS.lock().unwrap();
    events
        .iter()
        .filter(|(event, _)| event == name)
        .map(|(_, json)| json.clone())
        .collect()
}

pub fn until<T>(what: &str, seconds: u64, mut check: impl FnMut() -> Option<T>) -> T {
    let deadline = Instant::now() + Duration::from_secs(seconds);
    loop {
        if let Some(value) = check() {
            return value;
        }
        assert!(Instant::now() < deadline, "timed out waiting for {what}");
        std::thread::sleep(Duration::from_millis(25));
    }
}

/// This process's directory, removed when the next run starts.
pub fn home() -> &'static Path {
    static HOME: OnceLock<PathBuf> = OnceLock::new();
    HOME.get_or_init(|| {
        // Short: a Unix socket's path has room for 104 bytes.
        let name = std::env::current_exe().unwrap();
        let name = name
            .file_stem()
            .unwrap()
            .to_str()
            .unwrap()
            .split('-')
            .next()
            .unwrap();
        let home = PathBuf::from(format!("/private/tmp/harbor-engine-{name}"));
        let _ = std::fs::remove_dir_all(&home);
        std::fs::create_dir_all(home.join("tmp")).unwrap();
        home
    })
}

pub fn config() -> Value {
    json!({
        "dataDir": home().join("data"),
        "cacheDir": home().join("cache"),
        "downloadDir": home().join("downloads"),
        "ytDlp": home().join("yt-dlp"),
        "isolated": true, "log": std::env::var_os("HARBOR_ENGINE_LOG").is_some(),
    })
}

/// The engine the tests of one file share.
pub fn engine() {
    static STARTED: OnceLock<()> = OnceLock::new();
    STARTED.get_or_init(|| {
        // Before the engine and its threads exist.
        std::env::set_var("TMPDIR", home().join("tmp"));
        std::env::remove_var("XDG_RUNTIME_DIR");
        start(&config()).unwrap();
    });
}

/// A runtime for the servers the tests run; the engine has its own.
pub fn runtime() -> &'static tokio::runtime::Runtime {
    static RUNTIME: OnceLock<tokio::runtime::Runtime> = OnceLock::new();
    RUNTIME.get_or_init(|| tokio::runtime::Runtime::new().unwrap())
}

pub fn serve(router: axum::Router) -> String {
    runtime().block_on(async {
        let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
        let origin = format!("http://{}", listener.local_addr().unwrap());
        tokio::spawn(async move { axum::serve(listener, router).await.unwrap() });
        origin
    })
}

pub struct Fetched {
    pub status: u16,
    pub headers: reqwest::header::HeaderMap,
    pub body: Vec<u8>,
}

pub fn get(url: &str, range: Option<&str>) -> Fetched {
    runtime().block_on(async {
        let mut request = reqwest::Client::new().get(url);
        if let Some(range) = range {
            request = request.header("range", range);
        }
        let response = tokio::time::timeout(Duration::from_secs(40), request.send())
            .await
            .expect("an answer in time")
            .unwrap();
        Fetched {
            status: response.status().as_u16(),
            headers: response.headers().clone(),
            body: response.bytes().await.unwrap().to_vec(),
        }
    })
}

/// Serves `bytes` with ranges, the way a video host does.
pub fn ranged(bytes: &[u8], headers: &axum::http::HeaderMap) -> axum::response::Response {
    let total = bytes.len();
    let range = headers
        .get("range")
        .and_then(|value| value.to_str().ok())
        .and_then(|value| value.strip_prefix("bytes="))
        .and_then(|value| value.split_once('-'));
    let response = axum::response::Response::builder()
        .header("content-type", "video/mp4")
        .header("accept-ranges", "bytes");
    let Some((start, end)) = range else {
        return response.body(bytes.to_vec().into()).unwrap();
    };
    let start: usize = start.parse().unwrap();
    let end = end.parse().unwrap_or(total - 1).min(total - 1);
    if start >= total {
        return response.status(416).body(Vec::new().into()).unwrap();
    }
    response
        .status(206)
        .header("content-range", format!("bytes {start}-{end}/{total}"))
        .body(bytes[start..=end].to_vec().into())
        .unwrap()
}
