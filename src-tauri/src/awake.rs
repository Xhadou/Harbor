//! Whether the PC and its screen have to stay awake. The page says that a film plays; on
//! Windows mpv's own report is heard too, so a page that hangs, fails or reloads in the middle
//! of a film does not keep the screen lit for the rest of the night.

/// One run of mpv. A run that is still ending must not speak for the next one.
pub(crate) type Run = u64;

#[derive(Default, Debug)]
pub(crate) struct Awake {
    page: bool,
    /// The latest run, and whether its picture moves. None while nothing plays in mpv, when
    /// the page alone decides: some videos play in the page itself.
    mpv: Option<(Run, bool)>,
}

impl Awake {
    pub(crate) fn needed(&self) -> bool {
        self.page && self.mpv.is_none_or(|(_, moving)| moving)
    }

    pub(crate) fn page_says(&mut self, playing: bool) {
        self.page = playing;
    }

    pub(crate) fn mpv_says(&mut self, run: Run, moving: bool) {
        if self.mpv.is_none_or(|(latest, _)| run >= latest) {
            self.mpv = Some((run, moving));
        }
    }

    /// Nothing is left of the film the page spoke of.
    pub(crate) fn mpv_ended(&mut self, run: Run) {
        if self.mpv.is_some_and(|(latest, _)| latest == run) {
            *self = Self::default();
        }
    }
}

/// What one run of mpv tells of itself, put together from its events.
#[derive(Default, Debug)]
pub(crate) struct Film {
    loaded: bool,
    paused: bool,
}

impl Film {
    pub(crate) fn moving(&self) -> bool {
        self.loaded && !self.paused
    }

    pub(crate) fn loaded(&mut self, loaded: bool) {
        self.loaded = loaded;
    }

    pub(crate) fn paused(&mut self, paused: bool) {
        self.paused = paused;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn playing() -> Awake {
        let mut awake = Awake::default();
        awake.mpv_says(1, true);
        awake.page_says(true);
        awake
    }

    #[test]
    fn a_playing_film_keeps_the_pc_awake() {
        assert!(!Awake::default().needed());
        assert!(playing().needed());
    }

    #[test]
    fn either_side_can_let_it_sleep() {
        let mut awake = playing();
        awake.page_says(false);
        assert!(!awake.needed());
        let mut awake = playing();
        awake.mpv_says(1, false);
        assert!(!awake.needed());
    }

    #[test]
    fn a_page_that_never_says_stop_is_not_believed_once_mpv_is_gone() {
        let mut awake = playing();
        awake.mpv_ended(1);
        assert!(!awake.needed());
        // The next film is announced again.
        awake.page_says(true);
        assert!(awake.needed());
    }

    #[test]
    fn a_video_in_the_page_needs_no_mpv() {
        let mut awake = Awake::default();
        awake.page_says(true);
        assert!(awake.needed());
    }

    #[test]
    fn the_run_before_does_not_speak_for_this_one() {
        let mut awake = playing();
        awake.mpv_says(2, true);
        awake.mpv_says(1, false);
        awake.mpv_ended(1);
        assert!(awake.needed());
        awake.mpv_ended(2);
        assert!(!awake.needed());
    }

    #[test]
    fn a_film_moves_from_loading_to_its_end_unless_paused() {
        let mut film = Film::default();
        // mpv reports "not paused" before there is a film, and again after its end.
        film.paused(false);
        assert!(!film.moving());
        film.loaded(true);
        assert!(film.moving());
        film.paused(true);
        assert!(!film.moving());
        film.paused(false);
        film.loaded(false);
        assert!(!film.moving());
    }
}
