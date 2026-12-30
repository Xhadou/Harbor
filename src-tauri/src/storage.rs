//! What Harbor keeps on the disk, for the Storage page, and the file the Data usage page's book
//! is written to.

use std::path::{Path, PathBuf};

use serde::Serialize;
use tauri::Manager;

#[derive(Serialize)]
#[serde(rename_all = "camelCase")]
pub struct StorageSizes {
    /// Of each asked file, in the order asked; null for one that is gone.
    files: Vec<Option<u64>>,
    stream_cache: u64,
    /// Where downloads go. Null when the system doesn't say.
    free: Option<u64>,
}

/// What a file takes up: a torrent's file has its full length from the start, and holes in it.
#[cfg(unix)]
fn taken(meta: &std::fs::Metadata) -> u64 {
    use std::os::unix::fs::MetadataExt;
    meta.len().min(meta.blocks() * 512)
}

#[cfg(not(unix))]
fn taken(meta: &std::fs::Metadata) -> u64 {
    meta.len()
}

fn folder_size(dir: &Path) -> u64 {
    let Ok(entries) = std::fs::read_dir(dir) else {
        return 0;
    };
    // A link's own size (`DirEntry::metadata` doesn't follow it), never what it points to.
    entries
        .flatten()
        .filter_map(|entry| {
            let meta = entry.metadata().ok()?;
            Some(if meta.is_dir() {
                folder_size(&entry.path())
            } else {
                taken(&meta)
            })
        })
        .sum()
}

/// The folder may not exist yet; its disk does.
fn free_space(dir: &Path) -> Option<u64> {
    dir.ancestors()
        .find(|dir| dir.exists())
        .and_then(free_space_of)
}

#[cfg(unix)]
#[allow(clippy::unnecessary_cast)] // The fields' types differ between systems.
fn free_space_of(dir: &Path) -> Option<u64> {
    use std::os::unix::ffi::OsStrExt;
    let path = std::ffi::CString::new(dir.as_os_str().as_bytes()).ok()?;
    let mut disk: libc::statvfs = unsafe { std::mem::zeroed() };
    let done = unsafe { libc::statvfs(path.as_ptr(), &mut disk) } == 0;
    done.then(|| disk.f_bavail as u64 * disk.f_frsize as u64)
}

#[cfg(windows)]
fn free_space_of(dir: &Path) -> Option<u64> {
    use std::os::windows::ffi::OsStrExt;
    #[link(name = "kernel32")]
    extern "system" {
        fn GetDiskFreeSpaceExW(
            directory: *const u16,
            free_to_caller: *mut u64,
            total: *mut u64,
            total_free: *mut u64,
        ) -> i32;
    }
    let path: Vec<u16> = dir.as_os_str().encode_wide().chain([0]).collect();
    let mut free = 0u64;
    let nothing = std::ptr::null_mut();
    let done = unsafe { GetDiskFreeSpaceExW(path.as_ptr(), &mut free, nothing, nothing) } != 0;
    done.then_some(free)
}

/// `stream_dir` and `playback_dir` are the folders chosen in Settings, empty for Harbor's own.
#[tauri::command]
pub async fn storage_sizes(
    app: tauri::AppHandle,
    files: Vec<String>,
    downloads_dir: String,
    stream_dir: String,
    playback_dir: String,
) -> Result<StorageSizes, String> {
    let cache = app.path().app_cache_dir().map_err(|e| e.to_string())?;
    let engine = match stream_dir.trim() {
        "" => cache.join("engine"),
        chosen => PathBuf::from(chosen).join("harbor-stream-cache"),
    };
    let playback = crate::temp_prune::playback_cache_dir(&cache, Some(&playback_dir)).ok();
    tauri::async_runtime::spawn_blocking(move || StorageSizes {
        files: files
            .iter()
            .map(|path| std::fs::metadata(path).ok().filter(|m| m.is_file()))
            .map(|meta| meta.map(|m| taken(&m)))
            .collect(),
        stream_cache: folder_size(&engine) + playback.as_deref().map_or(0, folder_size),
        free: free_space(Path::new(&downloads_dir)),
    })
    .await
    .map_err(|e| e.to_string())
}

fn book_path(app: &tauri::AppHandle) -> Result<PathBuf, String> {
    let dir = app.path().app_data_dir().map_err(|e| e.to_string())?;
    std::fs::create_dir_all(&dir).map_err(|e| e.to_string())?;
    Ok(dir.join("usage.json"))
}

#[tauri::command(async)]
pub fn usage_read(app: tauri::AppHandle) -> Result<Option<String>, String> {
    match std::fs::read(book_path(&app)?) {
        // A damaged file is the window's to throw away, whatever is in it.
        Ok(bytes) => Ok(Some(String::from_utf8_lossy(&bytes).into_owned())),
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(None),
        Err(e) => Err(e.to_string()),
    }
}

#[tauri::command(async)]
pub fn usage_write(app: tauri::AppHandle, content: String) -> Result<(), String> {
    crate::secret_vault::write_private_file(&book_path(&app)?, content.as_bytes())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn a_folder_is_as_big_as_what_is_in_it() {
        let dir = std::env::temp_dir().join(format!("harbor-storage-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(dir.join("inner")).unwrap();
        std::fs::write(dir.join("a"), vec![7u8; 5000]).unwrap();
        std::fs::write(dir.join("inner/b"), vec![7u8; 70_000]).unwrap();
        assert_eq!(folder_size(&dir), 75_000);
        assert_eq!(folder_size(&dir.join("none")), 0);
        // Asked about a folder that isn't there yet, its disk answers.
        assert!(free_space(&dir.join("not/yet")).unwrap() > 0);
        std::fs::remove_dir_all(&dir).unwrap();
    }

    #[cfg(unix)]
    #[test]
    fn holes_in_a_file_take_no_room() {
        let path = std::env::temp_dir().join(format!("harbor-holes-{}", uuid::Uuid::new_v4()));
        std::fs::File::create(&path)
            .unwrap()
            .set_len(1 << 30)
            .unwrap();
        assert!(taken(&std::fs::metadata(&path).unwrap()) < 1 << 20);
        std::fs::remove_file(&path).unwrap();
    }
}
