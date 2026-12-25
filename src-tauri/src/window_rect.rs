//! Where windows go on Windows' screens, in whole pixels. Only arithmetic, so it is tested on
//! every system; `windows_shell/frame.rs` does what it says.

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub(crate) struct Rect {
    pub(crate) x: i32,
    pub(crate) y: i32,
    pub(crate) w: i32,
    pub(crate) h: i32,
}

impl Rect {
    pub(crate) fn from_edges(left: i32, top: i32, right: i32, bottom: i32) -> Self {
        Self {
            x: left,
            y: top,
            w: right.saturating_sub(left),
            h: bottom.saturating_sub(top),
        }
    }

    pub(crate) fn right(self) -> i32 {
        self.x.saturating_add(self.w)
    }

    pub(crate) fn bottom(self) -> i32 {
        self.y.saturating_add(self.h)
    }

    fn area(self) -> i64 {
        i64::from(self.w.max(0)) * i64::from(self.h.max(0))
    }

    fn shared_with(self, other: Self) -> i64 {
        Self::from_edges(
            self.x.max(other.x),
            self.y.max(other.y),
            self.right().min(other.right()),
            self.bottom().min(other.bottom()),
        )
        .area()
    }

    fn distance_to(self, other: Self) -> i64 {
        let gap = |start: i32, end: i32, from: i32, to: i32| {
            i64::from(
                (from.saturating_sub(end))
                    .max(start.saturating_sub(to))
                    .max(0),
            )
        };
        let across = gap(self.x, self.right(), other.x, other.right());
        let down = gap(self.y, self.bottom(), other.y, other.bottom());
        across.max(down)
    }

    /// The same size where it fits, moved as little as possible to be inside `area`.
    fn inside(self, area: Self) -> Self {
        let (w, h) = (self.w.min(area.w), self.h.min(area.h));
        Self {
            x: self.x.clamp(area.x, area.right() - w),
            y: self.y.clamp(area.y, area.bottom() - h),
            w,
            h,
        }
    }
}

pub(crate) const WIDESCREEN: f64 = 16.0 / 9.0;
/// Outside these the window would be a strip that holds no controls.
const NARROWEST: f64 = 0.5;
const WIDEST: f64 = 2.8;

/// What a picture-in-picture window's place depends on besides the video.
#[derive(Clone, Copy, Debug)]
pub(crate) struct Small {
    /// The smallest inside its controls fit in, at a display scale of 100%.
    pub(crate) minimum: (f64, f64),
    pub(crate) scale: f64,
    /// What the window has around its inside, in width and in height.
    pub(crate) frame: (i32, i32),
}

/// What it opens with: this wide, unless that makes it taller than this.
const SMALL_WIDTH: f64 = 480.0;
const SMALL_TALLEST: f64 = 400.0;
const SMALL_MARGIN: f64 = 24.0;

/// Width over height of the picture as shown. mpv reports the size before it turns the picture.
pub(crate) fn video_shape(width: Option<i64>, height: Option<i64>, turned: Option<i64>) -> f64 {
    let (Some(width), Some(height)) = (width.filter(|w| *w > 0), height.filter(|h| *h > 0)) else {
        return WIDESCREEN;
    };
    let shape = width as f64 / height as f64;
    let on_its_side = turned.is_some_and(|degrees| degrees.rem_euclid(180) == 90);
    let shape = if on_its_side { 1.0 / shape } else { shape };
    shape.clamp(NARROWEST, WIDEST)
}

fn pixels(length: f64) -> i32 {
    length.round() as i32
}

impl Small {
    /// A window whose inside has this width and the video's shape, or the smallest that both
    /// have the shape and hold the controls.
    fn sized(self, width: f64, shape: f64) -> (i32, i32) {
        let least = self.minimum.0.max(self.minimum.1 * shape) * self.scale;
        let w = pixels(width).max(least.ceil() as i32);
        let h = pixels(width / shape).max((least / shape).ceil() as i32);
        (w + self.frame.0, h + self.frame.1)
    }
}

/// The picture-in-picture window as it opens, in the bottom right corner of a screen's free
/// part.
pub(crate) fn small_window(work: Rect, small: Small, shape: f64) -> Rect {
    let width = SMALL_WIDTH.min(SMALL_TALLEST * shape) * small.scale;
    let (w, h) = small.sized(width, shape);
    let margin = pixels(SMALL_MARGIN * small.scale);
    Rect {
        x: work.right() - w - margin,
        y: work.bottom() - h - margin,
        w,
        h,
    }
    .inside(work)
}

/// The edge or corner a window is resized by.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct Grip {
    pub(crate) left: bool,
    pub(crate) right: bool,
    pub(crate) top: bool,
    pub(crate) bottom: bool,
}

impl Grip {
    /// From the number `WM_SIZING` comes with.
    pub(crate) fn from_sizing(edge: u32) -> Option<Self> {
        let grip = |left, right, top, bottom| {
            Some(Self {
                left,
                right,
                top,
                bottom,
            })
        };
        match edge {
            1 => grip(true, false, false, false),
            2 => grip(false, true, false, false),
            3 => grip(false, false, true, false),
            4 => grip(true, false, true, false),
            5 => grip(false, true, true, false),
            6 => grip(false, false, false, true),
            7 => grip(true, false, false, true),
            8 => grip(false, true, false, true),
            _ => None,
        }
    }
}

/// The size being dragged to, corrected so the inside keeps the video's shape. The side across
/// from the grip stays where it is.
pub(crate) fn keep_shape(wanted: Rect, grip: Grip, small: Small, shape: f64) -> Rect {
    let across = f64::from(wanted.w - small.frame.0);
    let down = f64::from(wanted.h - small.frame.1);
    let width = match (grip.left || grip.right, grip.top || grip.bottom) {
        (true, false) => across,
        (false, true) => down * shape,
        _ => across.max(down * shape),
    };
    let (w, h) = small.sized(width, shape);
    Rect {
        x: if grip.left {
            wanted.right() - w
        } else {
            wanted.x
        },
        y: if grip.top {
            wanted.bottom() - h
        } else {
            wanted.y
        },
        w,
        h,
    }
}

/// The small window for a video of another shape: as wide as before if that is not too tall,
/// and held at the edges it is nearest to, so one in a corner stays there.
pub(crate) fn reshape(window: Rect, work: Rect, small: Small, shape: f64) -> Rect {
    let tallest = (SMALL_TALLEST * small.scale)
        .max(f64::from(window.h - small.frame.1))
        .min(f64::from(work.h - small.frame.1));
    let width = f64::from(window.w - small.frame.0).min(tallest * shape);
    let (w, h) = small.sized(width, shape);
    let right_half = window.x + window.w / 2 > work.x + work.w / 2;
    let lower_half = window.y + window.h / 2 > work.y + work.h / 2;
    let moved = Rect {
        x: if right_half {
            window.right() - w
        } else {
            window.x
        },
        y: if lower_half {
            window.bottom() - h
        } else {
            window.y
        },
        w,
        h,
    };
    back_on_screen(moved, &[work]).unwrap_or(moved)
}

/// Where a window goes when less than a quarter of it is on any screen, as after its screen was
/// unplugged. `None` when it can stay: people push windows partly off the edge on purpose.
pub(crate) fn back_on_screen(window: Rect, screens: &[Rect]) -> Option<Rect> {
    let seen: i64 = screens.iter().map(|s| window.shared_with(*s)).sum();
    if screens.is_empty() || seen * 4 >= window.area().max(1) {
        return None;
    }
    let nearest = screens
        .iter()
        .min_by_key(|screen| window.distance_to(**screen))?;
    Some(window.inside(*nearest))
}

/// A window's place on one screen carried over to another, no larger than fits there.
pub(crate) fn on_other_screen(window: Rect, from: Rect, to: Rect) -> Rect {
    Rect {
        x: to.x.saturating_add(window.x.saturating_sub(from.x)),
        y: to.y.saturating_add(window.y.saturating_sub(from.y)),
        ..window
    }
    .inside(to)
}

#[cfg(test)]
mod tests {
    use super::*;

    const fn small(scale: f64, frame: (i32, i32)) -> Small {
        Small {
            minimum: MINIMUM,
            scale,
            frame,
        }
    }
    const MINIMUM: (f64, f64) = (240.0, 135.0);
    const PLAIN: Small = small(1.0, NO_FRAME);
    const NO_FRAME: (i32, i32) = (0, 0);
    /// A 1920x1080 screen with a taskbar of 48.
    const WORK: Rect = rect(0, 0, 1920, 1032);

    const fn rect(x: i32, y: i32, w: i32, h: i32) -> Rect {
        Rect { x, y, w, h }
    }

    fn shape_of(window: Rect, frame: (i32, i32)) -> f64 {
        f64::from(window.w - frame.0) / f64::from(window.h - frame.1)
    }

    #[test]
    fn the_shape_is_the_picture_as_shown() {
        assert_eq!(video_shape(Some(1920), Some(1080), None), WIDESCREEN);
        assert_eq!(video_shape(Some(1440), Some(1080), Some(0)), 4.0 / 3.0);
        assert_eq!(video_shape(Some(1920), Some(1080), Some(90)), 9.0 / 16.0);
        assert_eq!(video_shape(Some(1920), Some(1080), Some(270)), 9.0 / 16.0);
        assert_eq!(video_shape(Some(1920), Some(1080), Some(180)), WIDESCREEN);
        for (w, h) in [(None, None), (Some(0), Some(0)), (Some(1920), Some(-1))] {
            assert_eq!(video_shape(w, h, None), WIDESCREEN);
        }
        assert_eq!(video_shape(Some(10_000), Some(10), None), WIDEST);
        assert_eq!(video_shape(Some(10), Some(10_000), None), NARROWEST);
    }

    #[test]
    fn the_small_window_opens_in_the_corner_clear_of_the_taskbar() {
        assert_eq!(
            small_window(WORK, PLAIN, WIDESCREEN),
            rect(1416, 738, 480, 270)
        );
        // A second screen at 150%, left of and above the first one.
        let work = rect(-2560, -300, 2560, 1368);
        assert_eq!(
            small_window(work, small(1.5, NO_FRAME), WIDESCREEN),
            rect(-756, 627, 720, 405)
        );
    }

    #[test]
    fn the_small_window_has_the_videos_shape_inside_its_frame() {
        for scale in [1.0, 1.25, 1.5, 1.75, 2.0] {
            for shape in [9.0 / 16.0, 4.0 / 3.0, WIDESCREEN, 2.39] {
                for frame in [NO_FRAME, (16, 9)] {
                    let window = small_window(rect(0, 0, 3840, 2112), small(scale, frame), shape);
                    let off = shape_of(window, frame) / shape - 1.0;
                    assert!(off.abs() < 0.006, "{shape} at {scale}: {window:?}");
                    assert!(f64::from(window.w - frame.0) >= MINIMUM.0 * scale);
                    assert!(f64::from(window.h - frame.1) >= MINIMUM.1 * scale);
                }
            }
        }
    }

    #[test]
    fn the_small_window_fits_a_screen_that_has_little_room() {
        let work = rect(0, 0, 400, 300);
        let window = small_window(work, small(2.0, NO_FRAME), WIDESCREEN);
        assert_eq!(window, rect(0, 0, 400, 300));
    }

    #[test]
    fn resizing_keeps_the_shape_and_the_side_across_from_the_grip() {
        let wanted = rect(100, 200, 700, 300);
        for edge in 1..=8 {
            let grip = Grip::from_sizing(edge).unwrap();
            for frame in [NO_FRAME, (16, 9)] {
                let got = keep_shape(wanted, grip, small(1.0, frame), WIDESCREEN);
                let off = shape_of(got, frame) / WIDESCREEN - 1.0;
                assert!(off.abs() < 0.005, "edge {edge}: {got:?}");
                if grip.left {
                    assert_eq!(got.right(), wanted.right(), "edge {edge}");
                } else {
                    assert_eq!(got.x, wanted.x, "edge {edge}");
                }
                if grip.top {
                    assert_eq!(got.bottom(), wanted.bottom(), "edge {edge}");
                } else {
                    assert_eq!(got.y, wanted.y, "edge {edge}");
                }
            }
        }
        assert_eq!(Grip::from_sizing(0), None);
        assert_eq!(Grip::from_sizing(9), None);
    }

    #[test]
    fn the_dragged_side_decides_the_size() {
        let wanted = rect(0, 0, 640, 100);
        let by = |edge| keep_shape(wanted, Grip::from_sizing(edge).unwrap(), PLAIN, WIDESCREEN);
        assert_eq!(by(2), rect(0, 0, 640, 360), "right edge: the width");
        assert_eq!(
            by(6),
            rect(0, 0, 240, 135),
            "bottom edge: the height, at least the minimum"
        );
        assert_eq!(by(8), rect(0, 0, 640, 360), "corner: whichever is larger");
    }

    #[test]
    fn it_never_gets_smaller_than_its_controls_need() {
        for scale in [1.0, 1.25, 2.0] {
            for shape in [9.0 / 16.0, WIDESCREEN, 2.39] {
                let grip = Grip::from_sizing(8).unwrap();
                let got = keep_shape(rect(5, 5, 1, 1), grip, small(scale, NO_FRAME), shape);
                assert!(f64::from(got.w) >= MINIMUM.0 * scale, "{got:?}");
                assert!(f64::from(got.h) >= MINIMUM.1 * scale, "{got:?}");
            }
        }
    }

    #[test]
    fn another_videos_shape_keeps_the_window_in_its_corner() {
        let corner = small_window(WORK, PLAIN, WIDESCREEN);
        let wide = reshape(corner, WORK, PLAIN, 2.39);
        assert_eq!(
            (wide.right(), wide.bottom()),
            (corner.right(), corner.bottom())
        );
        assert_eq!(wide.w, corner.w);
        let left = reshape(rect(10, 10, 480, 270), WORK, PLAIN, 4.0 / 3.0);
        assert_eq!(left, rect(10, 10, 480, 360));
        let upright = reshape(corner, WORK, PLAIN, 0.5);
        assert!(upright.h <= WORK.h && upright.y >= 0, "{upright:?}");
    }

    #[test]
    fn a_window_whose_screen_is_gone_comes_back_whole() {
        let gone = rect(2400, 700, 480, 270);
        assert_eq!(
            back_on_screen(gone, &[WORK]),
            Some(rect(1440, 700, 480, 270))
        );
        let far_left = rect(-3000, -800, 480, 270);
        assert_eq!(
            back_on_screen(far_left, &[WORK]),
            Some(rect(0, 0, 480, 270))
        );
        // It goes to the nearer of two.
        let second = rect(-1920, 0, 1920, 1080);
        assert_eq!(
            back_on_screen(rect(-2500, 100, 480, 270), &[WORK, second]),
            Some(rect(-1920, 100, 480, 270))
        );
        // Larger than what is left: it shrinks to fit.
        let huge = rect(5000, 0, 3000, 2000);
        assert_eq!(back_on_screen(huge, &[WORK]), Some(WORK));
    }

    #[test]
    fn a_window_that_can_be_seen_stays_where_it_was_put() {
        assert_eq!(back_on_screen(rect(1700, 900, 400, 200), &[WORK]), None);
        // Across two screens.
        let second = rect(1920, 0, 1920, 1080);
        assert_eq!(
            back_on_screen(rect(1700, 0, 480, 270), &[WORK, second]),
            None
        );
        assert_eq!(back_on_screen(rect(9000, 0, 480, 270), &[]), None);
    }

    #[test]
    fn a_window_goes_to_the_same_spot_on_the_other_screen() {
        let second = rect(1920, -200, 2560, 1392);
        assert_eq!(
            on_other_screen(rect(95, 95, 1280, 800), WORK, second),
            rect(2015, -105, 1280, 800)
        );
        let small = rect(1920, 0, 1280, 672);
        assert_eq!(
            on_other_screen(rect(600, 200, 1300, 800), WORK, small),
            rect(1920, 0, 1280, 672)
        );
    }
}
