use std::time::Duration;

use serde::Serialize;
use tauri::{Manager, ResourceId, Webview, Wry};
use tauri_plugin_updater::{Update, UpdaterExt};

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

/// A Windows build made before its update key exists has an empty one (docs/windows/RELEASING.md).
/// It must not download what it could never verify; the page then links to the release instead.
fn can_verify(config: &tauri::Config) -> bool {
    config
        .plugins
        .0
        .get("updater")
        .and_then(|updater| updater.get("pubkey"))
        .and_then(|key| key.as_str())
        .is_some_and(|key| !key.trim().is_empty())
}

/// What Tauri tells the updater's installer, and a restart, to start Harbor with: nothing. They
/// would repeat this start's arguments, and so resume the title or open the link it was for.
#[cfg(windows)]
pub(crate) fn no_launch_arguments() -> tauri::Env {
    let mut env = tauri::Env::default();
    // The first is the program, which both leave out themselves.
    env.args_os.truncate(1);
    env
}

/// The plugin's check with a limit on connecting. The download keeps it too, since the update
/// carries the client it was found with.
pub(crate) async fn find(from: &impl Manager<Wry>, timeout: u64) -> Result<Option<Update>, String> {
    if !can_verify(from.config()) {
        eprintln!("[harbor::update] this build has no update key and cannot install updates");
        return Ok(None);
    }
    let updater = from
        .updater_builder()
        .timeout(Duration::from_millis(timeout))
        .configure_client(|client| client.connect_timeout(CONNECT_TIMEOUT))
        .build()
        .map_err(|e| e.to_string())?;
    updater.check().await.map_err(|e| e.to_string())
}

#[tauri::command]
pub async fn app_update_check(
    webview: Webview,
    timeout: u64,
) -> Result<Option<FoundUpdate>, String> {
    let Some(update) = find(&webview, timeout).await? else {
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

#[cfg(test)]
mod tests {
    use super::can_verify;

    fn config(plugins: serde_json::Value) -> tauri::Config {
        serde_json::from_value(serde_json::json!({ "identifier": "a.b", "plugins": plugins }))
            .unwrap()
    }

    #[test]
    fn a_build_without_a_key_installs_nothing() {
        for plugins in [
            serde_json::json!({}),
            serde_json::json!({ "updater": { "pubkey": "" } }),
            serde_json::json!({ "updater": { "pubkey": "  " } }),
        ] {
            assert!(!can_verify(&config(plugins)));
        }
        let keyed = serde_json::json!({ "updater": { "pubkey": "dW50cnVzdGVk" } });
        assert!(can_verify(&config(keyed)));
    }
}
