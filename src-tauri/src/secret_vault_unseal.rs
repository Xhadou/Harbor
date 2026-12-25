//! What to make of Windows refusing to decrypt the sign-ins. Its service may be busy or not up
//! yet right after signing in to Windows, and that passes. Only what Windows says of the data
//! or its key means that the file is of no more use.

use std::time::Duration;

const WAITS_MS: [u64; 3] = [50, 150, 400];

/// `ERROR_INVALID_DATA` and `ERROR_INVALID_PARAMETER` are what Windows documents for damaged
/// content. The others come when the key was made with a password that is not known any more.
const LOST: [u32; 5] = [
    0x8007_000D, // ERROR_INVALID_DATA
    0x8007_0057, // ERROR_INVALID_PARAMETER
    0x8009_0003, // NTE_BAD_KEY
    0x8009_0005, // NTE_BAD_DATA
    0x8009_000B, // NTE_BAD_KEY_STATE
];

#[derive(Debug, PartialEq)]
pub(super) enum Unopened {
    /// The content can't be had back.
    Lost(String),
    /// It may well open the next time.
    NotNow(String),
}

/// `attempt` fails with Windows' code (an HRESULT) and its words.
pub(super) fn unseal<T>(
    mut attempt: impl FnMut() -> Result<T, (i32, String)>,
) -> Result<T, Unopened> {
    let mut waits = WAITS_MS.iter();
    loop {
        let (code, words) = match attempt() {
            Ok(content) => return Ok(content),
            Err(error) => error,
        };
        match waits.next() {
            Some(wait) => std::thread::sleep(Duration::from_millis(*wait)),
            None if LOST.contains(&(code as u32)) => return Err(Unopened::Lost(words)),
            None => return Err(Unopened::NotNow(words)),
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn failing(times: usize, code: u32) -> (usize, Result<&'static str, Unopened>) {
        let mut tries = 0;
        let result = unseal(|| {
            tries += 1;
            if tries <= times {
                Err((code as i32, "no".to_string()))
            } else {
                Ok("content")
            }
        });
        (tries, result)
    }

    #[test]
    fn a_passing_failure_is_tried_again() {
        // RPC_S_SERVER_UNAVAILABLE, and one that would mean damage if it stayed.
        for code in [0x8007_06BA, 0x8009_000B] {
            assert_eq!(failing(2, code), (3, Ok("content")));
        }
    }

    #[test]
    fn only_invalid_data_or_key_means_lost() {
        let tries = WAITS_MS.len() + 1;
        for code in LOST {
            let lost = Err(Unopened::Lost("no".to_string()));
            assert_eq!(failing(usize::MAX, code), (tries, lost));
        }
        // The service is away, access is denied, a file of Windows' own is missing, no memory.
        for code in [0x8007_06BA, 0x8007_0005, 0x8007_0002, 0x8007_000E] {
            let later = Err(Unopened::NotNow("no".to_string()));
            assert_eq!(failing(usize::MAX, code), (tries, later));
        }
    }
}
