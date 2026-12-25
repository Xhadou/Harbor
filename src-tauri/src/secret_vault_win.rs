//! Sign-ins on Windows: `secrets.bin` in the app's data folder, encrypted by Windows for the
//! signed-in user (DPAPI). Another account on the PC, or the disk in another PC, can't read it.

use std::path::{Path, PathBuf};

use windows::core::PCWSTR;
use windows::Win32::Foundation::{LocalFree, HLOCAL};
use windows::Win32::Security::Cryptography::{
    CryptProtectData, CryptUnprotectData, CRYPTPROTECT_UI_FORBIDDEN, CRYPT_INTEGER_BLOB,
};

use super::held::patiently;
use super::unseal::{unseal, Unopened};

pub(super) const FILE_NAME: &str = "secrets.bin";
/// Goes in front of the content, so that empty content is not empty for Windows and a later
/// format can be told apart.
const VERSION: u8 = 1;

pub(crate) fn seal(bytes: &[u8]) -> Result<Vec<u8>, String> {
    let mut content = Vec::with_capacity(bytes.len() + 1);
    content.push(VERSION);
    content.extend_from_slice(bytes);
    let input = blob(&content)?;
    let mut output = CRYPT_INTEGER_BLOB::default();
    unsafe {
        CryptProtectData(
            &input,
            PCWSTR::null(),
            None,
            None,
            None,
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut output,
        )
        .map_err(|e| format!("encrypting sign-ins failed: {e}"))?;
        Ok(take(output))
    }
}

fn open(bytes: &[u8]) -> Result<Vec<u8>, Unopened> {
    if bytes.is_empty() {
        return Err(Unopened::Lost("the sign-ins' file is empty".to_string()));
    }
    let mut content = unseal(|| decrypt(bytes))?;
    if content.first() != Some(&VERSION) {
        let words = "sign-ins were saved by another version of Harbor";
        return Err(Unopened::Lost(words.to_string()));
    }
    content.remove(0);
    Ok(content)
}

fn decrypt(bytes: &[u8]) -> Result<Vec<u8>, (i32, String)> {
    let input = blob(bytes).map_err(|e| (0, e))?;
    let mut output = CRYPT_INTEGER_BLOB::default();
    unsafe {
        CryptUnprotectData(
            &input,
            None,
            None,
            None,
            None,
            CRYPTPROTECT_UI_FORBIDDEN,
            &mut output,
        )
        .map_err(|e| (e.code().0, format!("decrypting sign-ins failed: {e}")))?;
        Ok(take(output))
    }
}

fn blob(bytes: &[u8]) -> Result<CRYPT_INTEGER_BLOB, String> {
    Ok(CRYPT_INTEGER_BLOB {
        cbData: u32::try_from(bytes.len()).map_err(|_| "sign-ins are too large".to_string())?,
        // Windows only reads it.
        pbData: bytes.as_ptr() as *mut u8,
    })
}

/// Copies what Windows allocated and gives it back, wiped.
unsafe fn take(output: CRYPT_INTEGER_BLOB) -> Vec<u8> {
    let held = std::slice::from_raw_parts_mut(output.pbData, output.cbData as usize);
    let copy = held.to_vec();
    held.fill(0);
    let _ = LocalFree(Some(HLOCAL(output.pbData.cast())));
    copy
}

/// `None` where nothing is saved. A file that is there but can't be opened any more (damaged, or
/// the Windows password was reset from outside) is put aside, so that Harbor starts signed out
/// and what is signed in from then on is encrypted again. One that can't be read just now, as
/// when a virus scanner holds it or Windows can't decrypt yet, stays where it is.
pub(super) fn read(path: &Path) -> Result<Option<String>, String> {
    let sealed = match patiently(|| std::fs::read(path)) {
        Ok(sealed) => sealed,
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => return Ok(None),
        Err(e) => return Err(e.to_string()),
    };
    let content = open(&sealed)
        .and_then(|bytes| String::from_utf8(bytes).map_err(|e| Unopened::Lost(e.to_string())));
    match content {
        Ok(content) => Ok(Some(content)),
        Err(Unopened::NotNow(error)) => {
            eprintln!("[secrets] {error}; left as it is");
            Err(error)
        }
        Err(Unopened::Lost(error)) => {
            let aside = free_name(path);
            eprintln!("[secrets] {error}; kept as {:?}", aside.file_name());
            match patiently(|| std::fs::rename(path, &aside)) {
                // Another window was first.
                Err(e) if e.kind() != std::io::ErrorKind::NotFound => Err(e.to_string()),
                _ => Ok(None),
            }
        }
    }
}

pub(super) fn write(path: &Path, content: &str) -> Result<(), String> {
    let sealed = seal(content.as_bytes())?;
    // Never at the cost of a file that can't be opened: reading puts that one aside, or fails
    // where it may open later.
    read(path)?;
    super::write_private_file(path, &sealed)
}

fn free_name(path: &Path) -> PathBuf {
    let mut name = path.with_extension("damaged.bin");
    let mut count = 1;
    while name.exists() {
        count += 1;
        name = path.with_extension(format!("damaged-{count}.bin"));
    }
    name
}

#[cfg(test)]
mod tests {
    use super::*;

    fn folder(name: &str) -> PathBuf {
        let dir = std::env::temp_dir().join(format!("harbor-Zoë-{name}-{}", std::process::id()));
        let _ = std::fs::remove_dir_all(&dir);
        std::fs::create_dir_all(&dir).unwrap();
        dir
    }

    #[test]
    fn sealed_content_opens_again() {
        let large = vec![0xA5u8; 1024 * 1024];
        for content in [&b""[..], "токен é 日本".as_bytes(), &large] {
            let sealed = seal(content).unwrap();
            assert_ne!(sealed, content);
            assert_eq!(open(&sealed).unwrap(), content);
        }
    }

    #[test]
    fn the_file_does_not_hold_the_plain_text() {
        let dir = folder("plain");
        let path = dir.join(FILE_NAME);
        assert_eq!(read(&path), Ok(None));
        write(&path, r#"{"token":"plain-text-token"}"#).unwrap();
        let raw = std::fs::read(&path).unwrap();
        assert!(!raw.windows(10).any(|part| part == b"plain-text"));
        assert_eq!(
            read(&path).unwrap().as_deref(),
            Some(r#"{"token":"plain-text-token"}"#)
        );
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_file_another_program_holds_is_not_taken_for_damaged() {
        use std::os::windows::fs::OpenOptionsExt;
        let dir = folder("held");
        let path = dir.join(FILE_NAME);
        write(&path, "one").unwrap();
        let hold = |path: &Path| {
            let mut options = std::fs::OpenOptions::new();
            options.read(true).share_mode(0).open(path).unwrap()
        };

        let holder = hold(&path);
        assert!(write(&path, "two").is_err());
        drop(holder);
        assert!(!dir.join("secrets.damaged.bin").exists());
        assert_eq!(read(&path).unwrap().as_deref(), Some("one"));

        let holder = hold(&path);
        let letting_go = std::thread::spawn(move || {
            std::thread::sleep(std::time::Duration::from_millis(100));
            drop(holder);
        });
        assert_eq!(read(&path).unwrap().as_deref(), Some("one"));
        letting_go.join().unwrap();
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_damaged_file_is_put_aside_and_kept() {
        let dir = folder("damaged");
        let path = dir.join(FILE_NAME);
        write(&path, "one").unwrap();
        let mut raw = std::fs::read(&path).unwrap();
        let middle = raw.len() / 2;
        raw[middle] ^= 0xFF;
        std::fs::write(&path, &raw).unwrap();

        assert_eq!(read(&path), Ok(None));
        assert!(!path.exists());
        assert_eq!(std::fs::read(dir.join("secrets.damaged.bin")).unwrap(), raw);

        write(&path, "two").unwrap();
        assert_eq!(read(&path).unwrap().as_deref(), Some("two"));

        // A second accident does not take the first one's place.
        std::fs::write(&path, b"").unwrap();
        write(&path, "three").unwrap();
        assert_eq!(std::fs::read(dir.join("secrets.damaged.bin")).unwrap(), raw);
        assert!(dir.join("secrets.damaged-2.bin").exists());
        std::fs::remove_dir_all(dir).unwrap();
    }

    #[test]
    fn a_file_another_program_holds_is_left_where_it_is() {
        use std::os::windows::fs::OpenOptionsExt;
        let dir = folder("held");
        let path = dir.join(FILE_NAME);
        write(&path, "one").unwrap();
        // Shared with nobody.
        let held = std::fs::OpenOptions::new()
            .read(true)
            .share_mode(0)
            .open(&path)
            .unwrap();
        assert!(read(&path).is_err());
        assert!(write(&path, "two").is_err());
        drop(held);
        assert_eq!(read(&path).unwrap().as_deref(), Some("one"));
        std::fs::remove_dir_all(dir).unwrap();
    }
}
