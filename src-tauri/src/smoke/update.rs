//! `--smoke-update` installs the update the build's feed offers, as the page's button does but
//! without the page. scripts/windows-update-test.ps1 looks at what is installed and running then.

use std::sync::atomic::{AtomicBool, Ordering};

use tauri::AppHandle;

const TIMEOUT_MS: u64 = 60_000;
/// How a run ends when nothing was installed; the installer itself ends the app with 0.
const NOT_INSTALLED: i32 = 3;

pub(crate) fn start(app: &AppHandle) {
    static STARTED: AtomicBool = AtomicBool::new(false);
    if !std::env::args().any(|arg| arg == "--smoke-update") || STARTED.swap(true, Ordering::SeqCst)
    {
        return;
    }
    let app = app.clone();
    tauri::async_runtime::spawn(async move {
        let why = match crate::app_update::find(&app, TIMEOUT_MS, None).await {
            Ok(None) => "the feed offers nothing newer".to_string(),
            Ok(Some(update)) => {
                eprintln!("[harbor::smoke] installing {}", update.version);
                match update.download_and_install(|_, _| {}, || {}).await {
                    Ok(()) => "the installer was not started".to_string(),
                    Err(error) => error.to_string(),
                }
            }
            Err(error) => error,
        };
        eprintln!("[harbor::smoke] no update installed: {why}");
        app.exit(NOT_INSTALLED);
    });
}
