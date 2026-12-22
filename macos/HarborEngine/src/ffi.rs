//! The C interface. Nothing here waits, and no panic leaves it.

use std::ffi::{c_char, c_void, CStr, CString};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::{Mutex, MutexGuard};

use serde_json::Value;

use crate::engine::Engine;
use crate::host::Config;
use crate::log_privacy::scrub;

/// `json` is the answer when `ok`, otherwise a JSON string saying what went wrong. It is valid
/// until the function returns.
pub type ReplyFn =
    unsafe extern "C" fn(context: *mut c_void, id: u64, ok: bool, json: *const c_char);
/// `name` and `json` are valid until the function returns.
pub type EventFn =
    unsafe extern "C" fn(context: *mut c_void, name: *const c_char, json: *const c_char);

#[derive(Clone, Copy)]
struct Callbacks {
    reply: ReplyFn,
    event: EventFn,
    context: *mut c_void,
}

// The caller promises both functions may be called with `context` from any thread.
unsafe impl Send for Callbacks {}
unsafe impl Sync for Callbacks {}

impl Callbacks {
    fn reply(&self, id: u64, result: Result<Value, String>) {
        // An error can quote the request that failed, and the app may show or log it.
        let (ok, json) = match result {
            Ok(value) => (true, value.to_string()),
            Err(error) => (
                false,
                Value::String(without_private_parts(&error)).to_string(),
            ),
        };
        let json = c_string(&json);
        unsafe { (self.reply)(self.context, id, ok, json.as_ptr()) }
    }

    fn event(&self, name: &str, json: &str) {
        let (name, json) = (c_string(name), c_string(json));
        unsafe { (self.event)(self.context, name.as_ptr(), json.as_ptr()) }
    }
}

enum Slot {
    Stopped,
    Running(Engine, Callbacks),
    Stopping,
}

static SLOT: Mutex<Slot> = Mutex::new(Slot::Stopped);

fn slot() -> MutexGuard<'static, Slot> {
    SLOT.lock().unwrap_or_else(|poisoned| poisoned.into_inner())
}

/// Subtitle sync answers with codes of plain words: "moonshine-python3-required".
fn is_worded_code(text: &str) -> bool {
    let words = text.split('-').collect::<Vec<_>>();
    words.len() > 1
        && words.iter().all(|word| {
            let letters = word.strip_suffix(|c: char| c.is_ascii_digit()).unwrap_or(word);
            (1..=16).contains(&letters.len()) && letters.bytes().all(|b| b.is_ascii_lowercase())
        })
}

/// Some errors open with a code the app acts on ("ROKU_MEDIA_ASSISTANT_MISSING: …"), which would
/// otherwise look like a token.
fn without_private_parts(error: &str) -> String {
    let (code, rest) = error.split_at(error.find(':').unwrap_or(error.len()));
    if is_worded_code(code) {
        return format!("{code}{}", scrub(rest));
    }
    match error.split_once(": ") {
        Some((code, rest)) if code.bytes().all(|b| b.is_ascii_uppercase() || b == b'_') => {
            format!("{code}: {}", scrub(rest))
        }
        _ => scrub(error),
    }
}

/// JSON escapes NUL, so nothing is lost.
fn c_string(text: &str) -> CString {
    CString::new(text).unwrap_or_default()
}

unsafe fn text(pointer: *const c_char) -> Option<String> {
    if pointer.is_null() {
        return None;
    }
    CStr::from_ptr(pointer).to_str().ok().map(str::to_string)
}

fn start(config: Option<String>, callbacks: Callbacks) -> Result<(), String> {
    let config = config.ok_or("configuration is missing or not UTF-8")?;
    let config: Config =
        serde_json::from_str(&config).map_err(|error| format!("configuration: {error}"))?;
    let mut slot = slot();
    match *slot {
        Slot::Running(..) => return Err("the engine is already running".into()),
        Slot::Stopping => return Err("the engine is still stopping".into()),
        Slot::Stopped => {}
    }
    let engine = Engine::start(config, move |name, json| callbacks.event(name, json))?;
    *slot = Slot::Running(engine, callbacks);
    Ok(())
}

/// Starts the engine and returns NULL, or a message to release with `harbor_engine_free_string`.
///
/// # Safety
/// `config` is a NUL-terminated string or NULL. `reply` and `event` may be called with `context`
/// from any thread until `harbor_engine_stop` has been answered.
#[no_mangle]
pub unsafe extern "C" fn harbor_engine_start(
    config: *const c_char,
    reply: ReplyFn,
    event: EventFn,
    context: *mut c_void,
) -> *mut c_char {
    let callbacks = Callbacks {
        reply,
        event,
        context,
    };
    let result = catch_unwind(AssertUnwindSafe(|| start(text(config), callbacks)))
        .unwrap_or_else(|_| Err("internal error".into()));
    match result {
        Ok(()) => std::ptr::null_mut(),
        Err(message) => c_string(&scrub(&message)).into_raw(),
    }
}

/// Asks for `method` with a JSON object of arguments. True means the answer comes through `reply`
/// with this `id`; false means the engine is not running and nothing will come.
///
/// # Safety
/// `method` and `args` are NUL-terminated strings or NULL.
#[no_mangle]
pub unsafe extern "C" fn harbor_engine_call(
    id: u64,
    method: *const c_char,
    args: *const c_char,
) -> bool {
    catch_unwind(AssertUnwindSafe(|| {
        let (Some(method), Some(args)) = (text(method), text(args)) else {
            return false;
        };
        let slot = slot();
        let Slot::Running(engine, callbacks) = &*slot else {
            return false;
        };
        let callbacks = *callbacks;
        engine.call(method, args, move |result| callbacks.reply(id, result));
        true
    }))
    .unwrap_or(false)
}

/// Stops the engine on a thread of its own. True means `reply` is called with this `id` when
/// everything is closed, and that no callback comes after it; false means it was not running.
#[no_mangle]
pub extern "C" fn harbor_engine_stop(id: u64) -> bool {
    catch_unwind(|| {
        let mut slot = slot();
        if !matches!(*slot, Slot::Running(..)) {
            return false;
        }
        let Slot::Running(engine, callbacks) = std::mem::replace(&mut *slot, Slot::Stopping) else {
            return false;
        };
        std::thread::spawn(move || {
            let _ = catch_unwind(AssertUnwindSafe(|| engine.stop()));
            *self::slot() = Slot::Stopped;
            callbacks.reply(id, Ok(Value::Null));
        });
        true
    })
    .unwrap_or(false)
}

/// Releases a string returned by `harbor_engine_start`.
///
/// # Safety
/// `string` came from this library and has not been released, or is NULL.
#[no_mangle]
pub unsafe extern "C" fn harbor_engine_free_string(string: *mut c_char) {
    if !string.is_null() {
        drop(CString::from_raw(string));
    }
}

#[cfg(test)]
mod tests {
    use super::without_private_parts;

    #[test]
    fn errors_keep_their_code_and_lose_their_urls() {
        assert_eq!(
            without_private_parts("ROKU_MEDIA_ASSISTANT_MISSING: install the channel"),
            "ROKU_MEDIA_ASSISTANT_MISSING: install the channel"
        );
        let error = without_private_parts("request: https://cdn.example/dl/s3cr3t?token=abcdef");
        assert!(error.contains("cdn.example"));
        assert!(!error.contains("s3cr3t") && !error.contains("abcdef"));
        assert_eq!(without_private_parts("moonshine-python3-required"), "moonshine-python3-required");
        assert_eq!(without_private_parts("0b8f42aa-11c4-4f7e-9f0e-1c2d3e4f5a6b"), "[REDACTED]");
    }
}
