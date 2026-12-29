//! Runs the yt-dlp that ships with the app, as a Tauri sidecar.

use std::time::Duration;

use tauri_plugin_shell::process::{Command, CommandChild, CommandEvent};
use tauri_plugin_shell::ShellExt;

use crate::trailer::{ytdlp_temp_dir, KillProcess, KillProcessOnDrop, YtDlpOutput};

impl KillProcess for CommandChild {
    fn terminate(self) {
        let _ = self.kill();
    }
}

fn ytdlp_sidecar(app: &crate::host::AppHandle, label: &str) -> Result<Command, String> {
    let command = app
        .shell()
        .sidecar("yt-dlp")
        .map_err(|error| format!("bundled yt-dlp {label} unavailable: {error}"))?;
    let dir = ytdlp_temp_dir();
    if std::fs::create_dir_all(&dir).is_err() {
        return Ok(command);
    }
    let path = dir.to_string_lossy().to_string();
    Ok(command
        .env("TMPDIR", &path)
        .env("TMP", &path)
        .env("TEMP", &path))
}

async fn collect_sidecar_output(
    command: Command,
    args: Vec<String>,
    label: &str,
) -> Result<YtDlpOutput, String> {
    let (mut events, child) = command
        .args(args)
        .spawn()
        .map_err(|error| format!("yt-dlp {label} could not start: {error}"))?;
    crate::proc_guard::adopt_id(child.pid());
    let mut child = KillProcessOnDrop(Some(child));
    let mut stdout = Vec::new();
    let mut stderr = Vec::new();
    while let Some(event) = events.recv().await {
        match event {
            CommandEvent::Stdout(mut bytes) => {
                stdout.append(&mut bytes);
                stdout.push(b'\n');
            }
            CommandEvent::Stderr(mut bytes) => {
                stderr.append(&mut bytes);
                stderr.push(b'\n');
            }
            CommandEvent::Terminated(status) => {
                child.disarm();
                return Ok(YtDlpOutput {
                    success: status.code == Some(0),
                    exit_code: status.code,
                    stdout,
                    stderr,
                });
            }
            CommandEvent::Error(error) => {
                return Err(format!("yt-dlp {label}: {error}"));
            }
            _ => {}
        }
    }
    Err(format!("yt-dlp {label} ended without an exit status"))
}

pub(crate) async fn run_yt_dlp(
    app: &crate::host::AppHandle,
    args: Vec<String>,
    timeout: Duration,
    label: &str,
) -> Result<YtDlpOutput, String> {
    let command = ytdlp_sidecar(app, label)?;
    let output = tokio::time::timeout(timeout, collect_sidecar_output(command, args, label))
        .await
        .map_err(|_| format!("yt-dlp {label} timed out"))??;
    Ok(output)
}
