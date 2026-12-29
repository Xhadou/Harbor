use std::time::Duration;

use serde::{Deserialize, Serialize};
use tauri::{Manager, ResourceId, Url, Webview, Wry};
use tauri_plugin_updater::{Update, UpdaterExt};

/// Shared out over the addresses a name has, so GitHub's four get three seconds each. The
/// plugin's own check sets none, and one address that never answers then used up the whole
/// check before the next was tried.
const CONNECT_TIMEOUT: Duration = Duration::from_secs(12);

/// The other edition of Harbor for the Mac. Its feed lies beside this one's `latest.json`.
#[derive(Clone, Copy, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Edition {
    Swift,
}

impl Edition {
    fn feed(self) -> &'static str {
        match self {
            Edition::Swift => "latest-swift.json",
        }
    }
}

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
/// carries the client it was found with. With an `edition` it looks at that one's feed, and
/// takes the version this app already has as well as a newer one.
pub(crate) async fn find(
    from: &impl Manager<Wry>,
    timeout: u64,
    edition: Option<Edition>,
) -> Result<Option<Update>, String> {
    if !can_verify(from.config()) {
        eprintln!("[harbor::update] this build has no update key and cannot install updates");
        return Ok(None);
    }
    let mut builder = from
        .updater_builder()
        .timeout(Duration::from_millis(timeout))
        .configure_client(|client| client.connect_timeout(CONNECT_TIMEOUT));
    let mut feeds = configured_feeds(from.config());
    #[cfg(debug_assertions)]
    {
        // Another feed (its `latest.json`) and the key it is signed for, to try updates locally.
        if let Ok(feed) = std::env::var("HARBOR_UPDATE_FEED") {
            feeds = vec![feed.parse().map_err(|e| format!("HARBOR_UPDATE_FEED: {e}"))?];
        }
        if let Ok(key) = std::env::var("HARBOR_UPDATE_KEY") {
            builder = builder.pubkey(key);
        }
    }
    if let Some(edition) = edition {
        for feed in &mut feeds {
            *feed = feed.join(edition.feed()).map_err(|e| e.to_string())?;
        }
        builder = builder.version_comparator(|running, found| not_older(&running, &found.version));
    }
    let updater = builder
        .endpoints(feeds)
        .and_then(|builder| builder.build())
        .map_err(|e| e.to_string())?;
    updater.check().await.map_err(|e| e.to_string())
}

#[tauri::command]
pub async fn app_update_check(
    webview: Webview,
    timeout: u64,
    edition: Option<Edition>,
) -> Result<Option<FoundUpdate>, String> {
    let Some(update) = find(&webview, timeout, edition).await? else {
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

fn configured_feeds(config: &tauri::Config) -> Vec<Url> {
    let feeds = config.plugins.0.get("updater").and_then(|updater| updater.get("endpoints"));
    feeds.and_then(|feeds| Vec::deserialize(feeds).ok()).unwrap_or_default()
}

fn not_older<V: PartialOrd>(running: &V, found: &V) -> bool {
    found >= running
}

/// Ends Harbor and opens it again. On the Mac a small helper waits for this process to end and
/// then opens whatever app lies in its place, which after a switch is the other edition.
#[tauri::command]
pub fn app_update_relaunch(app: tauri::AppHandle) -> Result<(), String> {
    #[cfg(target_os = "macos")]
    if let Some(bundle) = mac::running_bundle() {
        mac::reopen(std::process::id(), &bundle, "/usr/bin/open")
            .spawn()
            .map_err(|e| e.to_string())?;
        app.exit(0);
        return Ok(());
    }
    app.request_restart();
    Ok(())
}

#[cfg(target_os = "macos")]
mod mac {
    use std::os::unix::process::CommandExt;
    use std::path::{Path, PathBuf};
    use std::process::{Command, Stdio};

    /// $1 the process to wait for, $2 the app, $3 what opens it, the rest its first arguments.
    /// `Harbor Mac.app`, the name of earlier downloads, becomes `Harbor.app` on the way unless
    /// one lies beside it. Wherever the app ends up, that is what is opened.
    const REOPEN: &str = r#"
while /bin/kill -0 "$1" 2>/dev/null; do /bin/sleep 0.1; done
app="$2"; opener="$3"; shift 3
if [ "${app##*/}" = "Harbor Mac.app" ]; then
  new="${app%/*}/Harbor.app"
  if [ ! -e "$new" ] && [ ! -L "$new" ]; then
    /bin/mv "$app" "$new" 2>/dev/null
    [ -e "$app" ] || app="$new"
  fi
fi
exec "$opener" "$@" "$app"
"#;

    /// The `.app` this process runs from; none for a bare development binary. The path is the one
    /// it was started with, also when the app there has been replaced since.
    pub fn running_bundle() -> Option<PathBuf> {
        bundle_of(&std::env::current_exe().ok()?)
    }

    fn bundle_of(executable: &Path) -> Option<PathBuf> {
        let macos = executable.parent()?;
        let bundle = macos.parent()?.parent()?;
        (macos.ends_with("Contents/MacOS") && bundle.extension()? == "app")
            .then(|| bundle.to_path_buf())
    }

    pub fn reopen(pid: u32, bundle: &Path, opener: &str) -> Command {
        let mut helper = Command::new("/bin/sh");
        helper
            .args(["-c", REOPEN, "harbor-reopen"])
            .arg(pid.to_string())
            .arg(bundle)
            .arg(opener)
            .stdin(Stdio::null())
            .process_group(0);
        // `open` starts the app without this one's environment, which holds a trial's switches.
        #[cfg(debug_assertions)]
        for (name, value) in std::env::vars().filter(|(name, _)| name.starts_with("HARBOR_")) {
            helper.arg("--env").arg(format!("{name}={value}"));
        }
        helper
    }

    #[cfg(test)]
    mod tests {
        use super::*;

        /// Reopens `name` in a folder of its own, beside `others`, and says what was opened.
        fn opened(name: &str, others: &[&str]) -> (PathBuf, String) {
            let folder = std::env::temp_dir().join(format!(
                "harbor reopen \"$(x)\" {}-{}",
                std::process::id(),
                name.len() * 10 + others.len()
            ));
            let _ = std::fs::remove_dir_all(&folder);
            for app in others.iter().chain([&name]) {
                std::fs::create_dir_all(folder.join(app)).unwrap();
            }
            let mut ended = Command::new("/usr/bin/true").spawn().unwrap();
            ended.wait().unwrap();
            let output = reopen(ended.id(), &folder.join(name), "/bin/echo").output().unwrap();
            let said = String::from_utf8(output.stdout).unwrap();
            let path = said.trim_end().rsplit_once('/').unwrap().1.to_string();
            (folder, path)
        }

        #[test]
        fn the_old_name_is_given_up() {
            let (folder, app) = opened("Harbor Mac.app", &[]);
            assert_eq!(app, "Harbor.app");
            assert!(folder.join("Harbor.app").is_dir() && !folder.join("Harbor Mac.app").exists());
            std::fs::remove_dir_all(folder).unwrap();
        }

        #[test]
        fn another_harbor_beside_it_is_left_alone() {
            let (folder, app) = opened("Harbor Mac.app", &["Harbor.app"]);
            assert_eq!(app, "Harbor Mac.app");
            assert!(folder.join("Harbor Mac.app").is_dir());
            assert_eq!(std::fs::read_dir(folder.join("Harbor.app")).unwrap().count(), 0);
            std::fs::remove_dir_all(folder).unwrap();
        }

        #[test]
        fn any_other_name_stays() {
            let (folder, app) = opened("Harbor Test.app", &[]);
            assert_eq!(app, "Harbor Test.app");
            std::fs::remove_dir_all(folder).unwrap();
        }

        #[test]
        fn a_name_that_cannot_be_changed_opens_as_it_is() {
            use std::os::unix::fs::PermissionsExt;
            let folder = std::env::temp_dir().join(format!("harbor-locked-{}", std::process::id()));
            let app = folder.join("Harbor Mac.app");
            std::fs::create_dir_all(&app).unwrap();
            let allow = |mode| {
                std::fs::set_permissions(&folder, std::fs::Permissions::from_mode(mode)).unwrap()
            };
            allow(0o555);
            let mut ended = Command::new("/usr/bin/true").spawn().unwrap();
            ended.wait().unwrap();
            let output = reopen(ended.id(), &app, "/bin/echo").output().unwrap();
            allow(0o755);
            let said = String::from_utf8(output.stdout).unwrap();
            assert!(said.trim_end().ends_with("/Harbor Mac.app"), "{said}");
            std::fs::remove_dir_all(folder).unwrap();
        }

        #[test]
        fn only_an_app_is_reopened_this_way() {
            let app = Path::new("/Applications/Harbor Mac.app");
            assert_eq!(bundle_of(&app.join("Contents/MacOS/harbor")).as_deref(), Some(app));
            assert_eq!(bundle_of(Path::new("/code/src-tauri/target/debug/harbor")), None);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use tauri_plugin_updater::RemoteRelease;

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

    #[test]
    fn an_edition_is_taken_at_the_same_version_or_a_newer_one() {
        let release = |version: &str| {
            serde_json::from_value::<RemoteRelease>(serde_json::json!({
                "version": version, "platforms": {}
            }))
            .unwrap()
            .version
        };
        let running = release("1.10.0");
        assert!(not_older(&running, &release("1.10.0")));
        assert!(not_older(&running, &release("1.10.1")));
        assert!(!not_older(&running, &release("1.9.9")));
        assert!(!not_older(&running, &release("1.10.0-beta.1")));
    }

    #[test]
    fn the_swift_feed_lies_beside_the_configured_one() {
        let own: Url = "https://github.com/Xhadou/Harbor/releases/latest/download/latest.json"
            .parse()
            .unwrap();
        assert_eq!(
            own.join(Edition::Swift.feed()).unwrap().as_str(),
            "https://github.com/Xhadou/Harbor/releases/latest/download/latest-swift.json"
        );
    }
}
