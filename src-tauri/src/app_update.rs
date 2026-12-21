use std::time::Duration;

use serde::Serialize;
use tauri::{Manager, ResourceId, Webview};
use tauri_plugin_updater::UpdaterExt;

/// Shared out over the addresses a name has, so GitHub's four get three seconds each. The
/// plugin's own check sets none, and one address that never answers then used up the whole
/// check before the next was tried.
const CONNECT_TIMEOUT: Duration = Duration::from_secs(12);

/// What the plugin's `Update` class is built from.
#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct FoundUpdate {
    rid: ResourceId,
    current_version: String,
    version: String,
    body: Option<String>,
    raw_json: serde_json::Value,
}

/// The plugin's check with a limit on connecting. The download keeps it too, since the update
/// carries the client it was found with.
#[tauri::command]
pub async fn app_update_check(
    webview: Webview,
    timeout: u64,
) -> Result<Option<FoundUpdate>, String> {
    let updater = webview
        .updater_builder()
        .timeout(Duration::from_millis(timeout))
        .configure_client(|client| client.connect_timeout(CONNECT_TIMEOUT))
        .build()
        .map_err(|e| e.to_string())?;
    let Some(update) = updater.check().await.map_err(|e| e.to_string())? else {
        return Ok(None);
    };
    Ok(Some(FoundUpdate {
        current_version: update.current_version.clone(),
        version: update.version.clone(),
        body: update.body.clone(),
        raw_json: update.raw_json.clone(),
        rid: webview.resources_table().add(update),
    }))
}
