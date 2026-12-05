//! The two files shared with the Dock tile plug-in (macos/HarborDockTile), which runs
//! in a system process while Harbor is quit: the menu Harbor leaves for it, and the
//! choice it leaves for the next launch.

use std::path::Path;

pub const MENU_FILE: &str = "dock-menu.json";
pub const CHOICE_FILE: &str = "dock-choice.json";
/// An older choice is from a launch that never came up; acting on it later would surprise.
const CHOICE_LIFE_MS: u64 = 60_000;

pub fn save_menu(dir: &Path, json: &str) -> std::io::Result<()> {
    std::fs::create_dir_all(dir)?;
    // Renamed into place: the plug-in may read at any moment.
    let part = dir.join(format!("{MENU_FILE}.part"));
    std::fs::write(&part, json)?;
    std::fs::rename(part, dir.join(MENU_FILE))
}

/// The pending choice, removed so it is acted on once.
pub fn take_choice(dir: &Path, now_ms: u64) -> Option<serde_json::Value> {
    let path = dir.join(CHOICE_FILE);
    let bytes = std::fs::read(&path).ok()?;
    std::fs::remove_file(&path).ok()?;
    let choice: serde_json::Value = serde_json::from_slice(&bytes).ok()?;
    let age = now_ms.saturating_sub(choice.get("at")?.as_u64()?);
    (age <= CHOICE_LIFE_MS).then_some(choice)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn dir(name: &str) -> std::path::PathBuf {
        let dir = std::env::temp_dir().join(format!("harbor-dock-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        dir
    }

    #[test]
    fn saving_the_menu_creates_the_folder_and_replaces_the_file() {
        let dir = dir("menu");
        save_menu(&dir, "one").unwrap();
        save_menu(&dir, "two").unwrap();
        assert_eq!(std::fs::read_to_string(dir.join(MENU_FILE)).unwrap(), "two");
    }

    #[test]
    fn a_fresh_choice_is_taken_once() {
        let dir = dir("choice");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join(CHOICE_FILE), r#"{"action":"search","at":1000}"#).unwrap();
        assert_eq!(take_choice(&dir, 2000).unwrap()["action"], "search");
        assert_eq!(take_choice(&dir, 2000), None);
    }

    #[test]
    fn an_old_choice_is_dropped_and_removed() {
        let dir = dir("old");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(dir.join(CHOICE_FILE), r#"{"action":"search","at":1000}"#).unwrap();
        assert_eq!(take_choice(&dir, 1000 + CHOICE_LIFE_MS + 1), None);
        assert!(!dir.join(CHOICE_FILE).exists());
    }
}
