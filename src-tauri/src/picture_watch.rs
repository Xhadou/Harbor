//! After the graphics driver restarts, mpv's picture stays black although the film runs on:
//! its device is gone and it does not ask for another. This decides when to restart mpv's
//! video output, from what mpv logs and which video track it says is shown.

use std::time::{Duration, Instant};

/// The driver needs a moment before it hands out a new device.
const FIRST_WAIT: Duration = Duration::from_millis(1500);
/// By then a restarted output shows its picture, or mpv has given up on it.
const SETTLE: Duration = Duration::from_secs(4);
const MOST_TRIES: u32 = 4;
/// A loss this long after the last one is a new event, not the same one going on.
const FORGET: Duration = Duration::from_secs(60);

/// Whether a line of mpv's log says that the graphics device is gone.
pub(crate) fn device_lost(level: &str, text: &str) -> bool {
    matches!(level, "fatal" | "error" | "warn")
        && [
            "Device lost",
            "DEVICE_REMOVED",
            "DEVICE_RESET",
            "DEVICE_HUNG",
        ]
        .iter()
        .any(|sign| text.contains(sign))
}

/// Another value for mpv's `vo` that means the same. mpv only restarts its output for a value
/// that changed.
pub(crate) fn other_name_for(vo: &str) -> String {
    match vo.split_once(',') {
        Some((first, _)) => first.to_string(),
        None if vo == "gpu" => "gpu,gpu-next".to_string(),
        None => format!("{vo},gpu"),
    }
}

#[derive(Default, Debug)]
pub(crate) struct PictureWatch {
    due: Option<Instant>,
    last: Option<Instant>,
    /// The last restart is not yet known to have worked.
    unproven: bool,
    tries: u32,
}

impl PictureWatch {
    pub(crate) fn lost(&mut self, now: Instant) {
        if self.due.is_some() {
            return;
        }
        if let Some(last) = self.last {
            let since = now.saturating_duration_since(last);
            // The old output still complains while it is taken down.
            if since < SETTLE {
                return;
            }
            if since >= FORGET {
                self.tries = 0;
            }
        }
        self.plan(now);
    }

    fn plan(&mut self, now: Instant) {
        if self.tries < MOST_TRIES {
            self.due = Some(now + FIRST_WAIT * 2_u32.pow(self.tries));
        }
    }

    /// True when the output is to be restarted now. `has_picture` is whether mpv has a video
    /// track selected; it drops the track when it cannot open an output.
    pub(crate) fn restart_now(&mut self, now: Instant, has_picture: bool) -> bool {
        if let Some(due) = self.due {
            if now < due {
                return false;
            }
            self.due = None;
            self.last = Some(now);
            self.unproven = true;
            self.tries += 1;
            return true;
        }
        let settled = self
            .last
            .is_some_and(|last| now.saturating_duration_since(last) >= SETTLE);
        if self.unproven && settled {
            self.unproven = false;
            if !has_picture {
                self.plan(now);
            }
        }
        false
    }

    /// The film is over; whatever plays next opens an output of its own.
    pub(crate) fn clear(&mut self) {
        *self = Self::default();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The seconds at which the output was restarted, checked twice a second as mpv's loop does.
    fn restarts(
        watch: &mut PictureWatch,
        start: Instant,
        until: u64,
        lost: impl Fn(f64) -> bool,
        has_picture: impl Fn(f64) -> bool,
    ) -> Vec<f64> {
        (0..until * 2)
            .filter_map(|half| {
                let second = half as f64 / 2.0;
                let now = start + Duration::from_secs_f64(second);
                if lost(second) {
                    watch.lost(now);
                }
                watch
                    .restart_now(now, has_picture(second))
                    .then_some(second)
            })
            .collect()
    }

    #[test]
    fn only_serious_lines_about_the_device_count() {
        assert!(device_lost("error", "Device lost!\n"));
        assert!(device_lost("warn", "DXGI_ERROR_DEVICE_REMOVED"));
        assert!(!device_lost("v", "Device lost!"));
        assert!(!device_lost("error", "Failed to open file"));
    }

    #[test]
    fn the_output_gets_a_value_that_differs_and_means_the_same() {
        for vo in ["gpu-next", "gpu"] {
            let other = other_name_for(vo);
            assert_ne!(other, vo);
            assert_eq!(other.split(',').next(), Some(vo));
            assert_eq!(other_name_for(&other), vo);
        }
    }

    #[test]
    fn one_loss_is_one_restart_however_often_it_is_logged() {
        let mut watch = PictureWatch::default();
        let done = restarts(&mut watch, Instant::now(), 60, |s| s < 4.0, |_| true);
        assert_eq!(done, vec![1.5]);
    }

    #[test]
    fn an_output_that_does_not_open_is_tried_again_but_not_forever() {
        let mut watch = PictureWatch::default();
        let done = restarts(&mut watch, Instant::now(), 300, |s| s == 0.0, |_| false);
        assert_eq!(done, vec![1.5, 8.5, 18.5, 34.5]);
    }

    #[test]
    fn a_driver_that_stays_broken_is_left_alone_after_a_few_tries() {
        let mut watch = PictureWatch::default();
        // Every restart works for a moment, then the device is lost again.
        let done = restarts(&mut watch, Instant::now(), 60, |_| true, |_| true);
        assert_eq!(done.len(), MOST_TRIES as usize);
    }

    #[test]
    fn a_second_reset_much_later_counts_as_new() {
        let start = Instant::now();
        let mut watch = PictureWatch::default();
        watch.tries = MOST_TRIES;
        watch.last = Some(start);
        let later = start + FORGET;
        watch.lost(later);
        assert!(watch.restart_now(later + FIRST_WAIT, true));
    }

    #[test]
    fn nothing_is_restarted_for_a_film_that_has_ended() {
        let now = Instant::now();
        let mut watch = PictureWatch::default();
        watch.lost(now);
        watch.clear();
        assert!(!watch.restart_now(now + Duration::from_secs(10), false));
    }
}
