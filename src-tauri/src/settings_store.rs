use std::path::{Path, PathBuf};
use std::sync::{Mutex, MutexGuard, PoisonError};
use tauri::Manager;

static WRITES: LatestWrite = LatestWrite::new();

/// Writes made off the main thread, one at a time, of which only the newest matters: content
/// put in while another is being written replaces whatever still waits.
struct LatestWrite {
    waiting: Mutex<Option<(PathBuf, String)>>,
    /// Held for the whole of a write. Keeps how the last one went.
    writing: Mutex<Result<(), String>>,
}

impl LatestWrite {
    const fn new() -> Self {
        Self {
            waiting: Mutex::new(None),
            writing: Mutex::new(Ok(())),
        }
    }

    fn put(&self, path: PathBuf, content: String) {
        *lock(&self.waiting) = Some((path, content));
    }

    /// Returns once everything put in before the call is on disk, or could not be written.
    fn finish(&self, write: impl FnOnce(&Path, &[u8]) -> Result<(), String>) -> Result<(), String> {
        let mut last = lock(&self.writing);
        // Taken in a statement of its own, so that `put` never waits for a write.
        let next = lock(&self.waiting).take();
        if let Some((path, content)) = next {
            *last = write(&path, content.as_bytes());
        }
        last.clone()
    }
}

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(PoisonError::into_inner)
}

/// Writes what is still waiting. Called before reading and on the way out.
pub(crate) fn finish_writes() {
    if let Err(error) = WRITES.finish(crate::secret_vault::write_private_file) {
        eprintln!("[harbor::settings] could not save settings: {error}");
    }
}

fn settings_path(app: &tauri::AppHandle) -> Result<std::path::PathBuf, String> {
    let dir = app.path().app_data_dir().map_err(|e| e.to_string())?;
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    Ok(dir.join("settings.json"))
}

#[tauri::command]
pub fn settings_read(app: tauri::AppHandle) -> Result<Option<String>, String> {
    let path = settings_path(&app)?;
    finish_writes();
    match std::fs::read_to_string(&path) {
        Ok(s) => Ok(Some(s)),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(e.to_string()),
    }
}

// Writing waits for the disk, so not on the main thread. Answers once the content, or a newer
// one, is on disk.
#[tauri::command]
pub async fn settings_write(app: tauri::AppHandle, content: String) -> Result<(), String> {
    WRITES.put(settings_path(&app)?, content);
    tauri::async_runtime::spawn_blocking(|| WRITES.finish(crate::secret_vault::write_private_file))
        .await
        .map_err(|e| e.to_string())?
}

// Off the main thread: a keychain call can wait on the system asking the user.
#[tauri::command(async)]
pub fn secrets_read(app: tauri::AppHandle) -> Result<Option<String>, String> {
    crate::secret_vault::read(&app)
}

#[tauri::command(async)]
pub fn secrets_write(app: tauri::AppHandle, content: String) -> Result<(), String> {
    crate::secret_vault::write(&app, &content)
}

pub fn read_torrents_disabled(app: &tauri::AppHandle) -> bool {
    let Ok(path) = settings_path(app) else {
        return false;
    };
    let Ok(s) = std::fs::read_to_string(&path) else {
        return false;
    };
    parse_torrents_disabled(&s)
}

pub fn read_defer_torrent_engine(app: &tauri::AppHandle) -> bool {
    let Ok(path) = settings_path(app) else {
        return false;
    };
    let Ok(s) = std::fs::read_to_string(&path) else {
        return false;
    };
    parse_bool_flag(&s, "deferTorrentEngine")
}

fn parse_torrents_disabled(json: &str) -> bool {
    parse_bool_flag(json, "torrentsDisabled")
}

fn parse_bool_flag(json: &str, key: &str) -> bool {
    let needle = format!("\"{}\"", key);
    let Some(idx) = json.find(&needle) else {
        return false;
    };
    let rest = &json[idx + needle.len()..];
    let mut chars = rest.chars().peekable();
    while let Some(c) = chars.peek() {
        if c.is_whitespace() || *c == ':' {
            chars.next();
        } else {
            break;
        }
    }
    matches!(chars.next(), Some('t') | Some('T'))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn put(writes: &LatestWrite, content: &str) {
        writes.put(PathBuf::from("settings.json"), content.to_string());
    }

    #[test]
    fn only_the_newest_waiting_content_is_written_and_only_once() {
        let writes = LatestWrite::new();
        let mut written = Vec::new();
        put(&writes, "one");
        put(&writes, "two");
        for _ in 0..2 {
            writes
                .finish(|_, bytes| {
                    written.push(bytes.to_vec());
                    Ok(())
                })
                .unwrap();
        }
        assert_eq!(written, [b"two".to_vec()]);
    }

    #[test]
    fn whoever_finds_nothing_waiting_hears_how_the_last_write_went() {
        let writes = LatestWrite::new();
        put(&writes, "one");
        assert!(writes.finish(|_, _| Err("disk full".into())).is_err());
        assert!(writes.finish(|_, _| Ok(())).is_err());
        put(&writes, "two");
        assert!(writes.finish(|_, _| Ok(())).is_ok());
    }

    #[test]
    fn content_put_in_during_a_write_is_written_by_the_next() {
        let writes = LatestWrite::new();
        put(&writes, "one");
        writes
            .finish(|_, _| {
                put(&writes, "two");
                Ok(())
            })
            .unwrap();
        let mut next = Vec::new();
        writes
            .finish(|_, bytes| {
                next = bytes.to_vec();
                Ok(())
            })
            .unwrap();
        assert_eq!(next, b"two");
    }
}
