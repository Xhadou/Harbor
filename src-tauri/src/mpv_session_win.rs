//! What Harbor watches over while a film plays on Windows, fed from mpv's events: sound that
//! stalls after a pause, a picture lost with the graphics driver, a video of another shape, and
//! whether the PC has to stay awake. It lives on mpv's event thread, so nothing here waits:
//! neither for mpv nor for the window thread.

use std::sync::atomic::{AtomicU64, Ordering};
use std::time::Instant;

use libmpv2::events::{Event, EventContext, PropertyData};
use libmpv2::{Format, Mpv};
use tauri::AppHandle;

use crate::awake::{Film, Run};
use crate::mpv_resume_win::{queue, ResumeGuard};
use crate::picture_watch::{device_lost, other_name_for, PictureWatch};

const PICTURE_REPLY: u64 = 0x4842_5200_0000_0003;

/// Properties only this needs. The page is not told about them.
const OWN_PROPS: &[(&str, u64)] = &[("vid", 114), ("vo", 115)];

pub(crate) fn observe(events: &EventContext) {
    crate::mpv_resume_win::observe(events);
    for (name, id) in OWN_PROPS {
        if let Err(error) = events.observe_property(name, Format::String, *id) {
            eprintln!("[harbor::mpv] picture watch cannot see {name}: {error}");
        }
    }
}

pub(crate) struct Watch {
    app: AppHandle,
    run: Run,
    sound: ResumeGuard,
    picture: PictureWatch,
    film: Film,
    vo: String,
    /// The video track shown last, kept for when mpv has dropped it.
    track: Option<String>,
    has_picture: bool,
}

impl Watch {
    pub(crate) fn new(app: AppHandle) -> Self {
        static RUNS: AtomicU64 = AtomicU64::new(1);
        Self {
            app,
            run: RUNS.fetch_add(1, Ordering::Relaxed),
            sound: ResumeGuard::default(),
            picture: PictureWatch::default(),
            film: Film::default(),
            vo: "gpu-next".to_string(),
            track: None,
            has_picture: false,
        }
    }

    /// Learns from an event. Returns true for one that the page is not told about.
    pub(crate) fn on_event(&mut self, event: &Event<'_>) -> bool {
        let now = Instant::now();
        if self.sound.on_event(event, now) {
            return true;
        }
        match event {
            Event::CommandReply(PICTURE_REPLY) => return true,
            Event::LogMessage { level, text, .. } if device_lost(level, text) => {
                self.picture.lost(now);
            }
            Event::VideoReconfig => crate::mpv_window_win::video_changed(&self.app),
            Event::FileLoaded => self.follow(|film| film.loaded(true)),
            Event::EndFile(_) | Event::Shutdown => {
                self.picture.clear();
                self.follow(|film| film.loaded(false));
            }
            Event::PropertyChange { name, change, .. } => match (*name, change) {
                ("pause", PropertyData::Flag(paused)) => self.follow(|film| film.paused(*paused)),
                ("vid", PropertyData::Str(track)) => {
                    self.has_picture = *track != "no";
                    if self.has_picture && *track != "auto" {
                        self.track = Some(track.to_string());
                    }
                }
                ("vo", PropertyData::Str(vo)) => self.vo = vo.to_string(),
                _ => {}
            },
            _ => {}
        }
        matches!(event, Event::PropertyChange { name, .. }
            if OWN_PROPS.iter().any(|(own, _)| own == name))
    }

    fn follow(&mut self, change: impl FnOnce(&mut Film)) {
        change(&mut self.film);
        crate::power::mpv_says(self.run, self.film.moving());
    }

    pub(crate) fn tick(&mut self, mpv: &Mpv) {
        let now = Instant::now();
        self.sound.tick(mpv, now);
        if self.picture.restart_now(now, self.has_picture) {
            eprintln!("[harbor::mpv] graphics device lost, restarting the picture");
            self.restart_picture(mpv);
        }
    }

    /// The decoder goes first: it may hold on to the lost device as well.
    fn restart_picture(&self, mpv: &Mpv) {
        let Some(track) = &self.track else { return };
        let vo = other_name_for(&self.vo);
        for (name, value) in [("vid", "no"), ("vo", vo.as_str()), ("vid", track.as_str())] {
            if let Err(error) = queue(mpv, &["set", name, value], PICTURE_REPLY) {
                eprintln!("[harbor::mpv] picture not restarted: {error}");
            }
        }
    }
}

impl Drop for Watch {
    fn drop(&mut self) {
        crate::power::mpv_ended(self.run);
    }
}
