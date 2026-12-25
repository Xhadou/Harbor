//! After a long pause Windows' sound output sometimes comes back stalled: the clock creeps or
//! stands still although plenty is buffered. This watches playback after a resume and restarts
//! the sound output, then seeks to the same spot if that was not enough.
//!
//! Everything is read from mpv's events. Asking mpv for a property from the event thread has
//! blocked it for many seconds in exactly this situation.

use std::collections::VecDeque;
use std::ffi::CString;
use std::time::{Duration, Instant};

use libmpv2::events::{Event, EventContext, PropertyData};
use libmpv2::{Format, Mpv};

const MIN_PAUSE: Duration = Duration::from_secs(10);
const WATCH_FOR: Duration = Duration::from_secs(90);
const STALL: Duration = Duration::from_secs(6);
const SETTLE: Duration = Duration::from_secs(2);
const GIVE_UP: Duration = Duration::from_secs(24);
const PROOF: Duration = Duration::from_secs(3);

const RELOAD_REPLY: u64 = 0x4842_5200_0000_0001;
const SEEK_REPLY: u64 = 0x4842_5200_0000_0002;

/// Properties only this guard needs. The page is not told about them.
const OWN_PROPS: &[(&str, u64, Format)] = &[
    ("audio-pts", 102, Format::Double),
    ("core-idle", 107, Format::Flag),
    ("seeking", 108, Format::Flag),
    ("current-ao", 110, Format::String),
    ("speed", 113, Format::Double),
];

pub(crate) fn observe(events: &EventContext) {
    for (name, id, format) in OWN_PROPS {
        if let Err(error) = events.observe_property(name, *format, *id) {
            eprintln!("[harbor::mpv] resume guard cannot watch {name}: {error}");
        }
    }
}

/// What mpv last reported of the things that tell a stall from an ordinary wait.
#[derive(Default)]
struct Observed {
    time_pos: Option<f64>,
    audio_pts: Option<f64>,
    duration: Option<f64>,
    speed: Option<f64>,
    cached_ahead: Option<f64>,
    wasapi: bool,
    waiting_for_cache: Option<bool>,
    seeking: Option<bool>,
    core_idle: Option<bool>,
    ended: Option<bool>,
}

impl Observed {
    fn update(&mut self, name: &str, change: &PropertyData<'_>) {
        match (name, change) {
            ("time-pos", PropertyData::Double(n)) => self.time_pos = finite(*n),
            ("audio-pts", PropertyData::Double(n)) => self.audio_pts = finite(*n),
            ("duration", PropertyData::Double(n)) => self.duration = finite(*n),
            ("speed", PropertyData::Double(n)) => self.speed = finite(*n),
            ("demuxer-cache-duration", PropertyData::Double(n)) => self.cached_ahead = finite(*n),
            ("current-ao", PropertyData::Str(name)) => self.wasapi = *name == "wasapi",
            ("paused-for-cache", PropertyData::Flag(on)) => self.waiting_for_cache = Some(*on),
            ("seeking", PropertyData::Flag(on)) => self.seeking = Some(*on),
            ("core-idle", PropertyData::Flag(on)) => self.core_idle = Some(*on),
            ("eof-reached", PropertyData::Flag(on)) => self.ended = Some(*on),
            _ => {}
        }
    }

    /// Playback should be running: nothing explains a clock that stands still.
    fn should_be_moving(&self, media: f64) -> bool {
        self.wasapi
            && self.waiting_for_cache == Some(false)
            && self.seeking == Some(false)
            && self.core_idle == Some(false)
            && self.ended != Some(true)
            && self.cached_ahead.is_some_and(|seconds| seconds >= 10.0)
            && self
                .duration
                .is_some_and(|duration| duration > media + 20.0)
    }
}

fn finite(value: f64) -> Option<f64> {
    value.is_finite().then_some(value)
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Action {
    ReloadAudio,
    SeekTo(f64),
}

#[derive(Debug, Clone, Copy, PartialEq)]
enum Decision {
    Attempt(Action),
    Recovered(u8),
    Exhausted,
}

#[derive(Default)]
struct StallWatch {
    armed_at: Option<Instant>,
    attempts: u8,
    last_attempt_at: Option<Instant>,
    samples: VecDeque<(Instant, f64, f64)>,
    sample_speed: Option<f64>,
    own_seek_pending: bool,
}

impl StallWatch {
    fn clear(&mut self) {
        *self = Self::default();
    }

    fn arm(&mut self, now: Instant, paused_for: Duration) {
        self.clear();
        if paused_for >= MIN_PAUSE {
            self.armed_at = Some(now);
        }
    }

    /// A seek of our own must not be taken for one the person made.
    fn consume_own_seek(&mut self) -> bool {
        std::mem::take(&mut self.own_seek_pending)
    }

    fn assess(&mut self, seen: &Observed, now: Instant, playing: bool) -> Option<Decision> {
        let armed_at = self.armed_at?;
        if now.saturating_duration_since(armed_at) > WATCH_FOR {
            self.clear();
            return None;
        }
        let (Some(media), Some(audio), Some(speed)) = (seen.time_pos, seen.audio_pts, seen.speed)
        else {
            self.samples.clear();
            return None;
        };
        if !playing || speed <= 0.0 || !seen.should_be_moving(media) {
            self.samples.clear();
            return None;
        }
        if self.sample_speed != Some(speed) {
            self.samples.clear();
            self.sample_speed = Some(speed);
        }
        if let Some(at) = self.last_attempt_at {
            let elapsed = now.saturating_duration_since(at);
            if elapsed >= GIVE_UP {
                self.clear();
                return Some(Decision::Exhausted);
            }
            // The output restarting is not playback standing still.
            if elapsed < SETTLE {
                self.samples.clear();
                return None;
            }
        }
        self.samples.push_back((now, media, audio));
        while self.samples.len() > 1 && now.saturating_duration_since(self.samples[1].0) >= STALL {
            self.samples.pop_front();
        }
        if self.attempts > 0 && self.moved_since(now, PROOF, media, audio, speed, 0.6) {
            let stage = self.attempts;
            self.clear();
            return Some(Decision::Recovered(stage));
        }
        let &(oldest, _, _) = self.samples.front()?;
        // The clock may twitch during a stall, so it takes sustained poor progress, not an
        // exact standstill.
        if now.saturating_duration_since(oldest) < STALL
            || self.moved_since(now, STALL, media, audio, speed, 0.25)
        {
            return None;
        }
        let action = match self.attempts {
            0 => Action::ReloadAudio,
            1 => Action::SeekTo(media),
            _ => return None,
        };
        self.attempts += 1;
        self.last_attempt_at = Some(now);
        self.samples.clear();
        Some(Decision::Attempt(action))
    }

    /// Whether both clocks covered at least `share` of the time since the newest sample that
    /// is `span` old.
    fn moved_since(
        &self,
        now: Instant,
        span: Duration,
        media: f64,
        audio: f64,
        speed: f64,
        share: f64,
    ) -> bool {
        self.samples
            .iter()
            .rev()
            .find(|(at, _, _)| now.saturating_duration_since(*at) >= span)
            .is_some_and(|&(at, before_media, before_audio)| {
                let wanted = now.saturating_duration_since(at).as_secs_f64() * speed * share;
                media - before_media >= wanted && audio - before_audio >= wanted
            })
    }
}

/// One playback session's guard. It lives on mpv's event thread.
#[derive(Default)]
pub(crate) struct ResumeGuard {
    seen: Observed,
    watch: StallWatch,
    playing: bool,
    paused_at: Option<Instant>,
}

impl ResumeGuard {
    /// Learns from an event. Returns true for one that concerns only this guard.
    pub(crate) fn on_event(&mut self, event: &Event<'_>, now: Instant) -> bool {
        match event {
            Event::CommandReply(RELOAD_REPLY | SEEK_REPLY) => return true,
            Event::PropertyChange { name, change, .. } => {
                self.seen.update(name, change);
                if let ("pause", PropertyData::Flag(paused)) = (*name, change) {
                    self.on_pause(*paused, now);
                }
                return OWN_PROPS.iter().any(|(own, _, _)| own == name);
            }
            Event::Seek if !self.watch.consume_own_seek() => self.watch.clear(),
            Event::EndFile(_) | Event::FileLoaded | Event::Shutdown => {
                self.watch.clear();
                self.paused_at = None;
            }
            _ => {}
        }
        false
    }

    fn on_pause(&mut self, paused: bool, now: Instant) {
        self.playing = !paused;
        if paused {
            self.paused_at.get_or_insert(now);
            self.watch.clear();
        } else if let Some(paused_at) = self.paused_at.take() {
            self.watch
                .arm(now, now.saturating_duration_since(paused_at));
        }
    }

    pub(crate) fn tick(&mut self, mpv: &Mpv, now: Instant) {
        let result = match self.watch.assess(&self.seen, now, self.playing) {
            None => return,
            Some(Decision::Attempt(Action::ReloadAudio)) => {
                eprintln!("[harbor::mpv] sound stalled after a pause, restarting the output");
                queue(mpv, &["ao-reload"], RELOAD_REPLY)
            }
            Some(Decision::Attempt(Action::SeekTo(position))) => {
                eprintln!("[harbor::mpv] sound still stalled, seeking to the same spot");
                let queued = queue(
                    mpv,
                    &["seek", &format!("{position:.3}"), "absolute+exact"],
                    SEEK_REPLY,
                );
                self.watch.own_seek_pending = queued.is_ok();
                queued
            }
            Some(Decision::Recovered(attempts)) => {
                eprintln!("[harbor::mpv] sound recovered after {attempts} attempts");
                return;
            }
            Some(Decision::Exhausted) => {
                eprintln!("[harbor::mpv] sound did not recover");
                return;
            }
        };
        if let Err(error) = result {
            eprintln!("[harbor::mpv] sound recovery: {error}");
        }
    }
}

/// Whether an event is the guard's own and stays from the page.
pub(crate) fn is_private(event: &Event<'_>, guard: &mut Option<ResumeGuard>) -> bool {
    guard
        .as_mut()
        .is_some_and(|guard| guard.on_event(event, Instant::now()))
}

/// Does not wait for mpv, which may be the thing that hangs.
fn queue(mpv: &Mpv, args: &[&str], reply_id: u64) -> Result<(), String> {
    let args: Vec<CString> = args
        .iter()
        .map(|arg| CString::new(*arg).map_err(|_| "invalid command".to_string()))
        .collect::<Result<_, _>>()?;
    let mut pointers: Vec<*const std::os::raw::c_char> =
        args.iter().map(|arg| arg.as_ptr()).collect();
    pointers.push(std::ptr::null());
    let code = unsafe {
        libmpv2_sys::mpv_command_async(mpv.ctx.as_ptr(), reply_id, pointers.as_mut_ptr())
    };
    if code < 0 {
        return Err(format!("mpv_command_async rc={code}"));
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn playing_normally() -> Observed {
        let mut seen = Observed::default();
        seen.update("time-pos", &PropertyData::Double(500.0));
        seen.update("audio-pts", &PropertyData::Double(500.0));
        seen.update("duration", &PropertyData::Double(2000.0));
        seen.update("speed", &PropertyData::Double(1.0));
        seen.update("demuxer-cache-duration", &PropertyData::Double(300.0));
        seen.update("current-ao", &PropertyData::Str("wasapi"));
        seen.update("paused-for-cache", &PropertyData::Flag(false));
        seen.update("seeking", &PropertyData::Flag(false));
        seen.update("core-idle", &PropertyData::Flag(false));
        seen
    }

    fn armed(now: Instant) -> StallWatch {
        let mut watch = StallWatch::default();
        watch.arm(now, Duration::from_secs(77));
        watch
    }

    fn at(
        watch: &mut StallWatch,
        seen: &mut Observed,
        start: Instant,
        second: u64,
        position: f64,
    ) -> Option<Decision> {
        seen.update("time-pos", &PropertyData::Double(position));
        seen.update("audio-pts", &PropertyData::Double(position));
        watch.assess(seen, start + Duration::from_secs(second), true)
    }

    #[test]
    fn a_long_pause_is_not_mistaken_for_a_stall_right_after_resuming() {
        let now = Instant::now();
        let (mut seen, mut watch) = (playing_normally(), armed(now));
        for (second, position) in [(1, 500.0), (3, 500.0), (5, 500.5)] {
            assert_eq!(at(&mut watch, &mut seen, now, second, position), None);
        }
    }

    #[test]
    fn a_creeping_clock_gets_a_bounded_recovery() {
        let now = Instant::now();
        let (mut seen, mut watch) = (playing_normally(), armed(now));
        let decisions: Vec<_> = (0..=90)
            .filter_map(|second| {
                let position = 500.0 + (second / 3) as f64 * 0.1;
                at(&mut watch, &mut seen, now, second, position).map(|d| (second, d))
            })
            .collect();
        assert_eq!(
            decisions,
            vec![
                (6, Decision::Attempt(Action::ReloadAudio)),
                (14, Decision::Attempt(Action::SeekTo(500.4))),
                (38, Decision::Exhausted),
            ]
        );
    }

    #[test]
    fn a_restart_that_takes_a_while_is_not_followed_by_a_seek() {
        let now = Instant::now();
        let (mut seen, mut watch) = (playing_normally(), armed(now));
        let decisions: Vec<_> = (0..=40u64)
            .filter_map(|second| {
                // Restarted at 6 s, playing normally from 11 s.
                let position = 500.0 + second.saturating_sub(11) as f64;
                at(&mut watch, &mut seen, now, second, position)
            })
            .collect();
        assert_eq!(
            decisions,
            vec![
                Decision::Attempt(Action::ReloadAudio),
                Decision::Recovered(1)
            ]
        );
    }

    #[test]
    fn slow_playback_recovers_after_the_second_step() {
        let now = Instant::now();
        let (mut seen, mut watch) = (playing_normally(), armed(now));
        seen.update("speed", &PropertyData::Double(0.25));
        let decisions: Vec<_> = (0..=40u64)
            .filter_map(|second| {
                let position = 500.0 + second.saturating_sub(16) as f64 * 0.25;
                at(&mut watch, &mut seen, now, second, position)
            })
            .collect();
        assert_eq!(
            decisions,
            vec![
                Decision::Attempt(Action::ReloadAudio),
                Decision::Attempt(Action::SeekTo(500.0)),
                Decision::Recovered(2),
            ]
        );
    }

    #[test]
    fn playback_at_any_speed_is_left_alone() {
        for speed in [0.25, 0.5, 1.0, 2.0] {
            let now = Instant::now();
            let (mut seen, mut watch) = (playing_normally(), armed(now));
            seen.update("speed", &PropertyData::Double(speed));
            for second in 0..=20 {
                let position = 500.0 + second as f64 * speed;
                assert_eq!(at(&mut watch, &mut seen, now, second, position), None);
            }
        }
    }

    #[test]
    fn a_speed_change_starts_the_measurement_again() {
        let now = Instant::now();
        let (mut seen, mut watch) = (playing_normally(), armed(now));
        for second in 0..6 {
            assert_eq!(at(&mut watch, &mut seen, now, second, 500.0), None);
        }
        seen.update("speed", &PropertyData::Double(0.5));
        assert_eq!(at(&mut watch, &mut seen, now, 6, 500.0), None);
    }

    #[test]
    fn buffering_starts_the_measurement_again_and_clearing_ends_it() {
        let now = Instant::now();
        let (mut seen, mut watch) = (playing_normally(), armed(now));
        for second in 0..6 {
            assert_eq!(at(&mut watch, &mut seen, now, second, 500.0), None);
        }
        seen.update("paused-for-cache", &PropertyData::Flag(true));
        assert_eq!(at(&mut watch, &mut seen, now, 6, 500.0), None);
        seen.update("paused-for-cache", &PropertyData::Flag(false));
        for second in 7..13 {
            assert_eq!(at(&mut watch, &mut seen, now, second, 500.0), None);
        }
        assert_eq!(
            at(&mut watch, &mut seen, now, 13, 500.0),
            Some(Decision::Attempt(Action::ReloadAudio))
        );
        watch.clear();
        for second in 14..40 {
            assert_eq!(at(&mut watch, &mut seen, now, second, 500.0), None);
        }
    }

    #[test]
    fn ordinary_waits_are_never_treated_as_a_stall() {
        let changes: [(&str, PropertyData<'_>); 7] = [
            ("paused-for-cache", PropertyData::Flag(true)),
            ("seeking", PropertyData::Flag(true)),
            ("current-ao", PropertyData::Str("other")),
            ("demuxer-cache-duration", PropertyData::Double(2.0)),
            ("duration", PropertyData::Double(510.0)),
            ("eof-reached", PropertyData::Flag(true)),
            ("core-idle", PropertyData::Flag(true)),
        ];
        for (name, change) in changes {
            let now = Instant::now();
            let (mut seen, mut watch) = (playing_normally(), armed(now));
            seen.update(name, &change);
            for second in 0..=30 {
                assert_eq!(
                    at(&mut watch, &mut seen, now, second, 500.0),
                    None,
                    "{name}"
                );
            }
        }
    }

    #[test]
    fn a_short_pause_or_paused_playback_is_not_watched() {
        let now = Instant::now();
        let mut seen = playing_normally();
        let mut watch = StallWatch::default();
        watch.arm(now, Duration::from_secs(3));
        for second in 0..=30 {
            assert_eq!(at(&mut watch, &mut seen, now, second, 500.0), None);
        }
        let mut watch = armed(now);
        for second in 0..=30 {
            let later = now + Duration::from_secs(second);
            assert_eq!(watch.assess(&seen, later, false), None);
        }
    }

    fn change<'a>(name: &'a str, change: PropertyData<'a>) -> Event<'a> {
        Event::PropertyChange {
            name,
            change,
            reply_userdata: 0,
        }
    }

    #[test]
    fn only_the_guards_own_events_are_kept_from_the_page() {
        let mut guard = ResumeGuard::default();
        let now = Instant::now();
        assert!(guard.on_event(&change("audio-pts", PropertyData::Double(1.0)), now));
        assert!(guard.on_event(&Event::CommandReply(RELOAD_REPLY), now));
        assert!(!guard.on_event(&change("time-pos", PropertyData::Double(1.0)), now));
        assert!(!guard.on_event(&change("pause", PropertyData::Flag(true)), now));
        assert!(!guard.on_event(&Event::CommandReply(7), now));
        assert!(!guard.on_event(&Event::Seek, now));
    }

    #[test]
    fn a_seek_by_the_person_ends_the_watch_and_our_own_does_not() {
        let mut guard = ResumeGuard::default();
        let paused = Instant::now();
        let resumed = paused + Duration::from_secs(60);
        guard.on_event(&change("pause", PropertyData::Flag(true)), paused);
        guard.on_event(&change("pause", PropertyData::Flag(false)), resumed);
        assert!(guard.watch.armed_at.is_some());
        guard.watch.own_seek_pending = true;
        guard.on_event(&Event::Seek, resumed);
        assert!(guard.watch.armed_at.is_some());
        guard.on_event(&Event::Seek, resumed);
        assert!(guard.watch.armed_at.is_none());
    }
}
