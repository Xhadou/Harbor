//! What Harbor's native side fetched and sent, added up until the window asks (`usage_take`) and
//! writes it into the book (`src/lib/usage`). Here it is only ever added to a number: nothing
//! waits, and nothing is written.
//!
//! Left out: this device itself and the home network. A film that comes through the stream proxy
//! or the torrent engine is counted where it enters the device, not again where the player reads it.

use std::collections::HashMap;
use std::net::IpAddr;
use std::sync::atomic::{AtomicU64, Ordering::Relaxed};
use std::sync::{Arc, Mutex, OnceLock};

use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Kind {
    /// What the player reads. The window knows which title that is, or that it is a live channel.
    #[default]
    Film,
    Download,
    Trailer,
    Live,
    Other,
}

#[derive(Default)]
struct Sum {
    received: AtomicU64,
    sent: AtomicU64,
}

#[derive(Debug, PartialEq, Eq, Serialize)]
pub struct Use {
    pub kind: Kind,
    /// Which download it was.
    pub of: Option<String>,
    pub received: u64,
    pub sent: u64,
}

type Sums = HashMap<(Kind, Option<String>), Arc<Sum>>;

fn sums() -> &'static Mutex<Sums> {
    static SUMS: OnceLock<Mutex<Sums>> = OnceLock::new();
    SUMS.get_or_init(Default::default)
}

/// Adds to one sum. Empty for an address that doesn't count.
#[derive(Clone, Default)]
pub struct Meter(Option<Arc<Sum>>);

pub fn meter(kind: Kind, url: &str) -> Meter {
    meter_of(kind, None, url)
}

pub fn meter_of(kind: Kind, of: Option<&str>, url: &str) -> Meter {
    if !counts(url) && !(cfg!(test) && url.contains("/counted/")) {
        return Meter(None);
    }
    let mut sums = sums().lock().unwrap_or_else(|e| e.into_inner());
    Meter(Some(
        sums.entry((kind, of.map(str::to_string)))
            .or_default()
            .clone(),
    ))
}

impl Meter {
    pub fn got(&self, bytes: usize) {
        if let Some(sum) = &self.0 {
            sum.received.fetch_add(bytes as u64, Relaxed);
        }
    }

    pub fn gave(&self, bytes: usize) {
        if let Some(sum) = &self.0 {
            sum.sent.fetch_add(bytes as u64, Relaxed);
        }
    }

    /// The first line and the headers of an answer.
    pub fn head(&self, response: &reqwest::Response) {
        self.got(17 + head_size(response.headers()));
    }
}

/// As HTTP/1 writes them.
pub fn head_size(headers: &reqwest::header::HeaderMap) -> usize {
    headers
        .iter()
        .map(|(name, value)| name.as_str().len() + value.len() + 4)
        .sum()
}

/// What was added up since the last time.
pub fn take() -> Vec<Use> {
    let mut sums = sums().lock().unwrap_or_else(|e| e.into_inner());
    let mut used = Vec::new();
    sums.retain(|(kind, of), sum| {
        // Asked before the numbers are read: whoever still holds the sum may add to it later.
        let held = Arc::strong_count(sum) > 1;
        let received = sum.received.swap(0, Relaxed);
        let sent = sum.sent.swap(0, Relaxed);
        if received > 0 || sent > 0 {
            used.push(Use {
                kind: *kind,
                of: of.clone(),
                received,
                sent,
            });
        }
        held
    });
    used
}

#[allow(dead_code)] // The Swift app has its own meter.
#[crate::host::command]
pub fn usage_take() -> Vec<Use> {
    take()
}

/// False for this device, a file on it, and an address of the home network. The window has the
/// same rule (`counts` in usage/meter.ts).
pub fn counts(url: &str) -> bool {
    let Ok(url) = reqwest::Url::parse(url) else {
        return false;
    };
    if url.scheme() == "file" {
        return false;
    }
    let Some(host) = url.host_str() else {
        return false;
    };
    let host = host
        .trim_start_matches('[')
        .trim_end_matches([']', '.'])
        .to_ascii_lowercase();
    match host.parse::<IpAddr>() {
        Ok(ip) => !at_home(ip),
        Err(_) => {
            !(host.is_empty()
                || host == "localhost"
                || host.ends_with(".localhost")
                || host.ends_with(".local"))
        }
    }
}

fn at_home(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => {
            ip.is_loopback() || ip.is_private() || ip.is_link_local() || ip.is_unspecified()
        }
        IpAddr::V6(ip) => match ip.to_ipv4_mapped() {
            Some(ip) => at_home(IpAddr::V4(ip)),
            None => {
                ip.is_loopback()
                    || ip.is_unspecified()
                    || (ip.segments()[0] & 0xfe00) == 0xfc00
                    || (ip.segments()[0] & 0xffc0) == 0xfe80
            }
        },
    }
}

/// The player says how fast it reads (`cache-speed`), not how much. Asked once a second and
/// multiplied by the time gone by.
#[derive(Default)]
pub struct Reading {
    last: Option<std::time::Instant>,
}

impl Reading {
    /// `now` is asked once a second at most, for what plays and how many bytes a second come in.
    pub fn tick(&mut self, now: impl FnOnce() -> Option<(String, i64)>) {
        self.tick_at(std::time::Instant::now(), now);
    }

    fn tick_at(&mut self, at: std::time::Instant, now: impl FnOnce() -> Option<(String, i64)>) {
        let gone = match self.last {
            Some(last) => at.duration_since(last).as_secs_f64(),
            None => 0.0,
        };
        if self.last.is_some() && gone < 1.0 {
            return;
        }
        self.last = Some(at);
        if let Some((url, speed)) = now() {
            // After sleep the time gone by says nothing about what came.
            if speed > 0 && gone < 5.0 {
                meter(Kind::Film, &url).got((speed as f64 * gone) as usize);
            }
        }
    }
}

#[cfg(test)]
#[path = "usage_tests.rs"]
pub(crate) mod tests;
