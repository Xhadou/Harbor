//! Added for Harbor: what each torrent received from and sent to its peers, in a book the program
//! owns and hands to its sessions. The numbers on a live torrent are lost when it is paused or
//! removed; these are not.

use std::{
    collections::HashMap,
    sync::{
        atomic::{AtomicU64, Ordering},
        Arc, Mutex,
    },
};

use librqbit_core::Id20;

#[derive(Default)]
pub struct TrafficBook(Mutex<HashMap<Id20, Arc<TrafficCount>>>);

/// Bytes of the files' pieces; the protocol around them is not counted.
#[derive(Default)]
pub(crate) struct TrafficCount {
    pub received: AtomicU64,
    pub sent: AtomicU64,
}

impl TrafficBook {
    pub(crate) fn count(&self, info_hash: Id20) -> Arc<TrafficCount> {
        let mut counts = self.0.lock().unwrap_or_else(|e| e.into_inner());
        counts.entry(info_hash).or_default().clone()
    }

    /// Each torrent that moved anything, with what was received and what was sent.
    pub fn totals(&self) -> Vec<(Id20, u64, u64)> {
        let counts = self.0.lock().unwrap_or_else(|e| e.into_inner());
        counts
            .iter()
            .map(|(hash, count)| {
                let received = count.received.load(Ordering::Relaxed);
                (*hash, received, count.sent.load(Ordering::Relaxed))
            })
            .filter(|(_, received, sent)| *received > 0 || *sent > 0)
            .collect()
    }
}
