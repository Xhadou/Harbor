//! Opening Harbor's window where it was closed, when that is a screen of another scale than the
//! one it is made on. Tao then multiplies the window's size by the difference (WM_DPICHANGED).
//! Windows doesn't document whether a hidden window hears of the new scale when it is moved or
//! only once it is shown, so the place is checked both times. Only the decisions, tested on
//! every system; `window_placement.rs` does what they say.

/// Left and top of the whole window, width and height of its inside, in the screen's pixels.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Place {
    pub(crate) at: (i32, i32),
    pub(crate) size: (u32, u32),
}

/// The second time the window is on its screen already and keeps the size it is given. The
/// third is for a border that changed with the scale.
const TIMES: usize = 3;

/// Repeats `put`, which answers where the window should then be, until it is there.
pub(crate) fn settle(mut put: impl FnMut() -> Place, now: impl Fn() -> Option<Place>) -> Place {
    let mut wanted = put();
    for _ in 1..TIMES {
        if now().is_none_or(|now| now == wanted) {
            break;
        }
        wanted = put();
    }
    wanted
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) enum Opening {
    /// Not shown yet, or being dragged: ask again later, and remember nothing meanwhile.
    Undecided,
    /// The size changed as it was shown.
    PutBack,
    /// It is where it should be, or where the person has put it since.
    Done,
}

pub(crate) struct Shown {
    pub(crate) visible: bool,
    pub(crate) dragging: bool,
    /// Dragged, maximised or made full screen since.
    pub(crate) changed_by_hand: bool,
}

pub(crate) fn decide(shown: Shown, wanted: Place, now: Option<Place>) -> Opening {
    match now {
        _ if !shown.visible || shown.dragging => Opening::Undecided,
        _ if shown.changed_by_hand => Opening::Done,
        None => Opening::Undecided,
        Some(now) if now == wanted => Opening::Done,
        Some(_) => Opening::PutBack,
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::cell::{Cell, RefCell};

    /// When a hidden window hears that its screen has another scale.
    #[derive(Clone, Copy, PartialEq)]
    enum Hears {
        AtTheMove,
        WhenShown,
    }

    /// A window as Tao handles it, made on a screen at 100%. The one to the right of x = 1920
    /// has the scale `other`.
    struct Window {
        other: f64,
        hears: Hears,
        scale: Cell<f64>,
        visible: Cell<bool>,
        place: Cell<Place>,
        moves: Cell<usize>,
    }

    impl Window {
        fn made(other: f64, hears: Hears) -> Self {
            Self {
                other,
                hears,
                scale: Cell::new(1.0),
                visible: Cell::new(false),
                place: Cell::new(Place {
                    at: (300, 100),
                    size: (1280, 800),
                }),
                moves: Cell::new(0),
            }
        }

        fn hear(&self) {
            let place = self.place.get();
            let there = if place.at.0 >= 1920 { self.other } else { 1.0 };
            let by = there / self.scale.replace(there);
            let times = |side: u32| (f64::from(side) * by).round() as u32;
            self.place.set(Place {
                size: (times(place.size.0), times(place.size.1)),
                ..place
            });
        }

        fn put(&self, wanted: Place) -> Place {
            self.moves.set(self.moves.get() + 1);
            self.place.set(wanted);
            if self.visible.get() || self.hears == Hears::AtTheMove {
                self.hear();
            }
            wanted
        }

        fn open(&self, saved: Place) -> Place {
            settle(|| self.put(saved), || Some(self.place.get()))
        }

        fn show(&self) {
            self.visible.set(true);
            self.hear();
        }

        fn decide(&self, wanted: Place) -> Opening {
            let shown = Shown {
                visible: self.visible.get(),
                dragging: false,
                changed_by_hand: false,
            };
            decide(shown, wanted, Some(self.place.get()))
        }
    }

    const SAVED: Place = Place {
        at: (2200, 90),
        size: (1500, 900),
    };

    #[test]
    fn every_start_on_a_screen_of_another_scale_has_the_same_size() {
        for hears in [Hears::AtTheMove, Hears::WhenShown] {
            for other in [1.0, 1.25, 1.5, 2.0] {
                let mut saved = SAVED;
                for _ in 0..3 {
                    let window = Window::made(other, hears);
                    let wanted = window.open(saved);
                    assert_eq!(window.decide(wanted), Opening::Undecided);
                    window.show();
                    if window.decide(wanted) == Opening::PutBack {
                        window.open(wanted);
                    }
                    assert_eq!(window.decide(wanted), Opening::Done);
                    saved = window.place.get();
                }
                assert_eq!(saved, SAVED, "scale {other}");
            }
        }
    }

    #[test]
    fn it_is_put_back_only_where_the_size_changed() {
        let later = Window::made(1.5, Hears::WhenShown);
        let wanted = later.open(SAVED);
        later.show();
        assert_eq!(later.decide(wanted), Opening::PutBack);

        let same = Window::made(1.0, Hears::AtTheMove);
        let wanted = same.open(SAVED);
        assert_eq!(same.moves.get(), 1);
        same.show();
        assert_eq!(same.decide(wanted), Opening::Done);
    }

    #[test]
    fn a_window_that_takes_no_such_size_is_not_put_for_ever() {
        let times = RefCell::new(0);
        let placed = settle(
            || {
                *times.borrow_mut() += 1;
                SAVED
            },
            || {
                Some(Place {
                    at: SAVED.at,
                    size: (960, 600),
                })
            },
        );
        assert_eq!((placed, *times.borrow()), (SAVED, TIMES));
    }

    #[test]
    fn what_the_person_did_since_stays() {
        let elsewhere = Some(Place {
            at: (10, 10),
            size: (1000, 700),
        });
        let shown = |dragging, changed_by_hand| Shown {
            visible: true,
            dragging,
            changed_by_hand,
        };
        assert_eq!(decide(shown(false, true), SAVED, elsewhere), Opening::Done);
        assert_eq!(
            decide(shown(true, false), SAVED, elsewhere),
            Opening::Undecided
        );
        assert_eq!(decide(shown(false, false), SAVED, None), Opening::Undecided);
    }
}
