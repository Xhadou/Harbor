//! Runs the yt-dlp that ships with the app. The Tauri app starts it as a Tauri sidecar.

use std::path::PathBuf;
use std::process::Stdio;
use std::time::Duration;

use crate::host::AppHandle;
use crate::trailer::{ytdlp_temp_dir, YtDlpOutput};

fn executable(app: &AppHandle) -> Option<PathBuf> {
    if let Some(path) = &app.config().yt_dlp {
        return path.is_file().then(|| path.clone());
    }
    let directory = std::env::current_exe().ok()?.parent()?.to_path_buf();
    ["../Helpers/yt-dlp", "yt-dlp"]
        .iter()
        .map(|name| directory.join(name))
        .find(|path| path.is_file())
}

pub(crate) async fn run_yt_dlp(
    app: &AppHandle,
    args: Vec<String>,
    timeout: Duration,
    label: &str,
) -> Result<YtDlpOutput, String> {
    let path = executable(app).ok_or_else(|| format!("bundled yt-dlp {label} unavailable"))?;
    let mut command = tokio::process::Command::new(path);
    command.args(args).stdin(Stdio::null()).kill_on_drop(true);
    let temp = ytdlp_temp_dir();
    if std::fs::create_dir_all(&temp).is_ok() {
        for name in ["TMPDIR", "TMP", "TEMP"] {
            command.env(name, &temp);
        }
    }
    let output = tokio::time::timeout(timeout, command.output())
        .await
        .map_err(|_| format!("yt-dlp {label} timed out"))?
        .map_err(|error| format!("yt-dlp {label} could not start: {error}"))?;
    Ok(YtDlpOutput {
        success: output.status.success(),
        exit_code: output.status.code(),
        stdout: output.stdout,
        stderr: output.stderr,
    })
}
