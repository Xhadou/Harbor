//! The helpers' notes. They were written for a developer's terminal and can name a file, an
//! address or a stream's URL, so here they are dropped unless Swift asked for them, and scrubbed
//! by the same rules as the app's log when it did.

use std::io::Write;
use std::sync::atomic::{AtomicBool, Ordering};

static ENABLED: AtomicBool = AtomicBool::new(false);

pub fn enable(on: bool) {
    ENABLED.store(on, Ordering::Relaxed);
}

pub fn enabled() -> bool {
    ENABLED.load(Ordering::Relaxed)
}

pub fn write(text: &str) {
    let _ = writeln!(std::io::stderr(), "{}", crate::log_privacy::scrub(text));
}
