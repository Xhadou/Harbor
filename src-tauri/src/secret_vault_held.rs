//! On Windows a virus scanner or a backup may hold a file for a moment, and reading or
//! replacing it fails meanwhile. That is no damaged file: it is worth another try.

use std::io::{Error, Result};
use std::time::Duration;

const WAITS_MS: [u64; 5] = [20, 50, 100, 200, 400];

/// Another program has the file open (ERROR_SHARING_VIOLATION, ERROR_LOCK_VIOLATION).
pub(super) fn in_use(error: &Error) -> bool {
    matches!(error.raw_os_error(), Some(32 | 33))
}

/// Tries again, for less than a second, while something else holds the file. Replacing a file
/// that is open elsewhere is refused as ERROR_ACCESS_DENIED.
pub(super) fn patiently<T>(mut attempt: impl FnMut() -> Result<T>) -> Result<T> {
    for wait in WAITS_MS {
        match attempt() {
            Err(e) if in_use(&e) || e.raw_os_error() == Some(5) => {
                std::thread::sleep(Duration::from_millis(wait));
            }
            done => return done,
        }
    }
    attempt()
}

#[cfg(test)]
mod tests {
    use super::*;

    fn failing(times: usize, code: i32) -> (usize, Result<&'static str>) {
        let mut tries = 0;
        let result = patiently(|| {
            tries += 1;
            if tries <= times {
                Err(Error::from_raw_os_error(code))
            } else {
                Ok("content")
            }
        });
        (tries, result)
    }

    #[test]
    fn a_file_held_for_a_moment_is_tried_again() {
        for code in [5, 32, 33] {
            let (tries, result) = failing(2, code);
            assert_eq!((tries, result.unwrap()), (3, "content"));
        }
    }

    #[test]
    fn a_file_held_for_good_gives_up_with_the_reason() {
        let (tries, result) = failing(usize::MAX, 32);
        assert_eq!(tries, WAITS_MS.len() + 1);
        assert!(in_use(&result.unwrap_err()));
    }

    #[test]
    fn any_other_failure_is_answered_at_once() {
        let (tries, result) = failing(usize::MAX, 2);
        assert_eq!(tries, 1);
        assert!(!in_use(&result.unwrap_err()));
    }
}
