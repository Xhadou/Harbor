//! A temporary folder of this app's own. Harbor keeps trailers, subtitles, casts and updates in
//! folders like `%TEMP%\harbor-trailers`, empties them, and removes old ones at every start.
//! The other Harbor uses the very same names there.

use std::path::{Path, PathBuf};

const NAME: &str = "Harbor for Windows";

/// A Harbor started by another one, as after an update, has been given the folder already.
fn own_folder(temp: &Path) -> PathBuf {
    if temp.ends_with(NAME) {
        temp.to_path_buf()
    } else {
        temp.join(NAME)
    }
}

/// Before anything else runs: what is started later inherits it, and Rust, the page and the
/// updater all ask Windows, which looks at these two variables.
pub(crate) fn use_own_folder() {
    let folder = own_folder(&std::env::temp_dir());
    if let Err(error) = std::fs::create_dir_all(&folder) {
        eprintln!("[harbor::windows] no temporary folder of its own: {error}");
        return;
    }
    std::env::set_var("TMP", &folder);
    std::env::set_var("TEMP", &folder);
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn the_folder_does_not_nest_from_one_start_to_the_next() {
        let first = own_folder(Path::new(r"C:\Users\Zoë\AppData\Local\Temp\"));
        assert!(first.ends_with(r"Temp\Harbor for Windows"));
        assert_eq!(own_folder(&first), first);
    }
}
