//! What the shared helpers use from the program they run in: the same names as
//! `src-tauri/src/host.rs`, without Tauri.

use std::any::{Any, TypeId};
use std::collections::HashMap;
use std::ops::Deref;
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, OnceLock};

use serde::{Deserialize, Serialize};

pub(crate) use harbor_engine_command::command;

/// What Swift passes to `harbor_engine_start`, as JSON.
#[derive(Clone, Debug, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Config {
    /// For what outlives the cache: the speech models subtitle sync was told to download.
    pub data_dir: PathBuf,
    pub cache_dir: PathBuf,
    pub download_dir: PathBuf,
    /// The bundled yt-dlp, used until a newer verified release is in the cache. Without a path it
    /// is looked for beside the app's executable.
    #[serde(default)]
    pub yt_dlp: Option<PathBuf>,
    #[serde(default = "yes")]
    pub torrents_enabled: bool,
    /// Leaves the torrent session closed until something asks for it.
    #[serde(default)]
    pub defer_torrents: bool,
    /// For tests: servers listen on loopback only, torrents use no tracker, DHT or port mapping
    /// of their own, and nothing is fetched or tidied at start.
    #[serde(default)]
    pub isolated: bool,
    /// Writes the helpers' notes to stderr, private parts removed.
    #[serde(default)]
    pub log: bool,
}

fn yes() -> bool {
    true
}

type Emit = Box<dyn Fn(&str, &str) + Send + Sync>;
type States = HashMap<TypeId, Box<dyn Any + Send + Sync>>;

struct Inner {
    config: Config,
    emit: Emit,
    states: OnceLock<States>,
    stopping: AtomicBool,
}

#[derive(Clone)]
pub struct AppHandle(Arc<Inner>);

impl AppHandle {
    pub fn new(config: Config, emit: impl Fn(&str, &str) + Send + Sync + 'static) -> Self {
        Self(Arc::new(Inner {
            config,
            emit: Box::new(emit),
            states: OnceLock::new(),
            stopping: AtomicBool::new(false),
        }))
    }

    pub fn config(&self) -> &Config {
        &self.0.config
    }

    /// Set once, before the first call is answered.
    pub fn manage(&self, states: Managed) {
        let _ = self.0.states.set(states.0);
    }

    pub fn begin_stopping(&self) {
        self.0.stopping.store(true, Ordering::SeqCst);
    }
}

#[derive(Default)]
pub struct Managed(States);

impl Managed {
    pub fn with<T: Any + Send + Sync>(mut self, state: T) -> Self {
        self.0.insert(TypeId::of::<T>(), Box::new(state));
        self
    }
}

/// A piece of the engine's state, as `tauri::State`.
pub struct State<'a, T: Send + Sync + 'static>(&'a T);

impl<'a, T: Send + Sync + 'static> State<'a, T> {
    pub fn inner(&self) -> &'a T {
        self.0
    }
}

impl<T: Send + Sync + 'static> Deref for State<'_, T> {
    type Target = T;
    fn deref(&self) -> &T {
        self.0
    }
}

pub struct Paths<'a>(&'a Config);

impl Paths<'_> {
    pub fn app_data_dir(&self) -> Result<PathBuf, String> {
        Ok(self.0.data_dir.clone())
    }

    pub fn app_cache_dir(&self) -> Result<PathBuf, String> {
        Ok(self.0.cache_dir.clone())
    }

    pub fn download_dir(&self) -> Result<PathBuf, String> {
        Ok(self.0.download_dir.clone())
    }
}

pub trait Manager {
    fn path(&self) -> Paths<'_>;
    fn state<T: Send + Sync + 'static>(&self) -> State<'_, T>;
}

impl Manager for AppHandle {
    fn path(&self) -> Paths<'_> {
        Paths(&self.0.config)
    }

    fn state<T: Send + Sync + 'static>(&self) -> State<'_, T> {
        let state = self
            .0
            .states
            .get()
            .and_then(|states| states.get(&TypeId::of::<T>()))
            .and_then(|state| state.downcast_ref::<T>())
            .expect("state is managed before the engine answers calls");
        State(state)
    }
}

pub trait Emitter {
    fn emit<P: Serialize>(&self, event: &str, payload: P) -> Result<(), String>;
}

impl Emitter for AppHandle {
    fn emit<P: Serialize>(&self, event: &str, payload: P) -> Result<(), String> {
        let json = serde_json::to_string(&payload).map_err(|error| error.to_string())?;
        (self.0.emit)(event, &json);
        Ok(())
    }
}

/// Progress of one call, as `tauri::ipc::Channel`. Here it is an event carrying the call's id.
pub struct Channel<T> {
    app: AppHandle,
    event: &'static str,
    id: String,
    kind: std::marker::PhantomData<fn(T)>,
}

impl<T: Serialize> Channel<T> {
    pub fn new(app: AppHandle, event: &'static str, id: String) -> Self {
        Self {
            app,
            event,
            id,
            kind: std::marker::PhantomData,
        }
    }

    pub fn send(&self, message: T) -> Result<(), String> {
        self.app.emit(
            self.event,
            serde_json::json!({ "id": self.id, "event": message }),
        )
    }
}

/// As `tauri::async_runtime`: the engine has one tokio runtime, and everything here runs on it or
/// on a thread that entered it.
pub mod async_runtime {
    use std::future::Future;

    pub fn block_on<F: Future>(future: F) -> F::Output {
        tokio::runtime::Handle::current().block_on(future)
    }

    pub fn spawn<F>(future: F) -> tokio::task::JoinHandle<F::Output>
    where
        F: Future + Send + 'static,
        F::Output: Send + 'static,
    {
        tokio::spawn(future)
    }
}

pub fn stays_local(app: &AppHandle) -> bool {
    app.config().isolated
}

pub fn stopping(app: &AppHandle) -> bool {
    app.0.stopping.load(Ordering::SeqCst)
}

/// The player is Swift's. Callers name the playing file among the protected ones instead.
pub async fn playing_file(_app: &AppHandle) -> Result<Option<PathBuf>, String> {
    Ok(None)
}
