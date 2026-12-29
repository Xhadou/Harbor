//! One run of the engine, from start to stop: its tokio runtime, its state and the calls in
//! flight.

use std::panic::AssertUnwindSafe;
use std::time::Duration;

use futures_util::FutureExt;
use serde_json::Value;
use tokio::runtime::Runtime;
use tokio::sync::watch;
use tokio_util::sync::CancellationToken;
use tokio_util::task::TaskTracker;

use crate::host::{AppHandle, Config, Managed};
use crate::stream_proxy::ProxyState;
use crate::{commands, discord_rp, download, note, stream_proxy, thumbs, torrent_engine};

pub const STOPPED: &str = "engine stopped";
const CALLS_TO_END: Duration = Duration::from_secs(3);
const TASKS_TO_END: Duration = Duration::from_secs(3);
const PROXY_CLEANUP: Duration = Duration::from_secs(5 * 60);

pub struct Engine {
    app: AppHandle,
    runtime: Runtime,
    ready: watch::Receiver<bool>,
    cancel: CancellationToken,
    calls: TaskTracker,
}

impl Engine {
    /// Returns once the runtime exists; the servers open behind it and calls wait for them.
    pub fn start(
        config: Config,
        emit: impl Fn(&str, &str) + Send + Sync + 'static,
    ) -> Result<Self, String> {
        // Casting and torrents use rustls, which needs one process-wide provider.
        let _ = rustls::crypto::ring::default_provider().install_default();
        note::enable(config.log);
        let runtime = tokio::runtime::Builder::new_multi_thread()
            .thread_name("harbor-engine")
            .enable_all()
            .build()
            .map_err(|error| format!("engine runtime: {error}"))?;
        let app = AppHandle::new(config, emit);
        let (ready_tx, ready) = watch::channel(false);
        runtime.spawn(open(app.clone(), ready_tx));
        Ok(Self {
            app,
            runtime,
            ready,
            cancel: CancellationToken::new(),
            calls: TaskTracker::new(),
        })
    }

    /// Runs one command. `answer` is called once from the runtime, unless the engine stops with
    /// the call stuck; whoever stops it treats what is still open as stopped.
    pub fn call(
        &self,
        method: String,
        args: String,
        answer: impl FnOnce(Result<Value, String>) + Send + 'static,
    ) {
        let app = self.app.clone();
        let mut ready = self.ready.clone();
        let cancel = self.cancel.clone();
        let work = async move {
            if ready.wait_for(|ready| *ready).await.is_err() {
                return Err("engine could not start".to_string());
            }
            commands::run(&app, &method, &args).await
        };
        let task = async move {
            let result = tokio::select! {
                biased;
                _ = cancel.cancelled() => Err(STOPPED.to_string()),
                result = AssertUnwindSafe(work).catch_unwind() => {
                    result.unwrap_or_else(|_| Err("internal error".to_string()))
                }
            };
            answer(result);
        };
        self.runtime.spawn(self.calls.track_future(task));
    }

    /// Ends every call, closes the servers and helper processes and drops the runtime. Blocks.
    pub fn stop(self) {
        self.app.begin_stopping();
        self.cancel.cancel();
        self.calls.close();
        let mut ready = self.ready.clone();
        let opened = self.runtime.block_on(async {
            let _ = tokio::time::timeout(CALLS_TO_END, self.calls.wait()).await;
            matches!(
                tokio::time::timeout(CALLS_TO_END, ready.wait_for(|ready| *ready)).await,
                Ok(Ok(_))
            )
        });
        if opened {
            // As `shutdown_services` in src-tauri/src/lib.rs. Each is guarded on its own: one
            // that fails must not keep the others open.
            let _entered = self.runtime.enter();
            let app = &self.app;
            guarded(|| thumbs::shutdown(app));
            guarded(|| stream_proxy::shutdown(app));
            guarded(crate::cast_server::stop);
            guarded(torrent_engine::stop);
            guarded(|| discord_rp::shutdown(app));
        }
        self.runtime.shutdown_timeout(TASKS_TO_END);
    }
}

fn guarded(work: impl FnOnce()) {
    let _ = std::panic::catch_unwind(AssertUnwindSafe(work));
}

async fn open(app: AppHandle, ready: watch::Sender<bool>) {
    let isolated = app.config().isolated;
    let proxy = if isolated {
        ProxyState::start_on([127, 0, 0, 1]).await
    } else {
        ProxyState::start().await
    }
    .unwrap_or_else(|error| {
        eprintln!("[stream-proxy] failed to start: {error}");
        ProxyState::placeholder()
    });
    app.manage(
        Managed::default()
            .with(proxy.clone())
            .with(thumbs::ThumbsState::new())
            .with(download::DownloadState::new())
            .with(discord_rp::DiscordState::new()),
    );
    torrent_engine::ensure_started_on_setup(&app);
    let discord = app.clone();
    std::thread::spawn(move || discord_rp::run_loop(discord));
    let _ = ready.send(true);

    if !isolated {
        tokio::task::spawn_blocking(|| {
            crate::trailer::sweep_cache();
            crate::trailer::sweep_ytdlp_extractions();
        });
        let updates = app.clone();
        tokio::spawn(async move { crate::ytdlp_update::warm(&updates).await });
    }
    loop {
        tokio::time::sleep(PROXY_CLEANUP).await;
        proxy.gc_idle().await;
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::mpsc;

    fn ask(engine: &Engine, method: &str) -> Result<Value, String> {
        let (tx, rx) = mpsc::channel();
        engine.call(method.into(), "{}".into(), move |answer| {
            tx.send(answer).unwrap()
        });
        rx.recv_timeout(Duration::from_secs(10)).unwrap()
    }

    #[test]
    fn a_panic_is_an_error_and_the_engine_goes_on() {
        let dir = std::env::temp_dir().join(format!("harbor-engine-unit-{}", uuid::Uuid::new_v4()));
        let config = serde_json::from_value(serde_json::json!({
            "dataDir": dir, "cacheDir": dir, "downloadDir": dir,
            "torrentsEnabled": false, "isolated": true,
        }))
        .unwrap();
        let engine = Engine::start(config, |_, _| {}).unwrap();
        assert_eq!(ask(&engine, "panic"), Err("internal error".into()));
        assert_eq!(
            ask(&engine, "torrent_engine_list"),
            Ok(serde_json::json!([]))
        );
        engine.stop();
    }
}
