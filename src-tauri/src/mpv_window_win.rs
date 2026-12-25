//! The video on Windows: mpv draws in a child window of Harbor's, below the see-through web
//! view. This places that window. The arithmetic is separate so it is tested on every system.

use crate::mpv::{map_css_geometry, MpvGeometry};

#[cfg(windows)]
mod surface;
#[cfg(windows)]
pub(crate) use surface::{
    fill, force_below, has_video, main_hwnd, place, place_again, place_again_soon,
    place_when_ready, remember, reset, set_visible, video_changed, video_children,
};

/// The child window's box in whole pixels: x, y, width, height. The edges are rounded, not
/// the size, so a box that reaches the window's edge or touches another box leaves no gap.
pub(crate) fn child_rect(css: &MpvGeometry, client_w: f64, client_h: f64) -> (i32, i32, i32, i32) {
    let client_w = client_w.max(1.0);
    let client_h = client_h.max(1.0);
    let native = map_css_geometry(css, client_w, client_h);
    let (x, width) = whole_pixels(native.x, native.width, client_w);
    let (y, height) = whole_pixels(native.y, native.height, client_h);
    (x, y, width, height)
}

fn whole_pixels(start: f64, length: f64, limit: f64) -> (i32, i32) {
    let first = start.round().clamp(0.0, limit - 1.0);
    let last = (start + length).round().clamp(first + 1.0, limit);
    (first as i32, (last - first) as i32)
}

/// Smallest client extent that can still show a video surface. The main window
/// is configured with a 960x600 minimum, so anything below this is not a real
/// resize.
const MIN_EMBED_CLIENT: i32 = 64;

/// Reject iconic/transient client rectangles, preserving the last video size.
/// mpv also follows its parent independently; the native child guard below
/// covers that path before mpv's renderer consumes the size change.
fn surface_is_hidden(minimized: bool, client_width: i32, client_height: i32) -> bool {
    minimized || client_width < MIN_EMBED_CLIENT || client_height < MIN_EMBED_CLIENT
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn minimized_and_zero_client_rects_keep_the_last_surface() {
        // Iconic dimensions differ across Windows configurations.
        assert!(surface_is_hidden(true, 1920, 1032));
        assert!(surface_is_hidden(false, 144, 19));
        assert!(surface_is_hidden(false, 0, 0));
        assert!(!surface_is_hidden(false, 1920, 1032));
        assert!(!surface_is_hidden(false, 960, 600));
    }

    /// What the page reports for a window of this many pixels at this display scale.
    fn at_scale(client_w: f64, client_h: f64, scale: f64) -> MpvGeometry {
        let (w, h) = (client_w / scale, client_h / scale);
        MpvGeometry {
            css_left: 0.0,
            css_top: 0.0,
            css_width: w,
            css_height: h,
            css_view_w: w,
            css_view_h: h,
        }
    }

    #[test]
    fn the_full_window_is_filled_exactly_at_every_display_scale() {
        for scale in [1.0, 1.25, 1.5, 2.0] {
            for (w, h) in [(1920, 1032), (1281, 803), (2560, 1393), (3839, 2159)] {
                let css = at_scale(w as f64, h as f64, scale);
                assert_eq!(
                    child_rect(&css, w as f64, h as f64),
                    (0, 0, w, h),
                    "scale {scale}"
                );
                // Browsers report whole CSS pixels for the viewport.
                let whole = MpvGeometry {
                    css_width: css.css_width.floor(),
                    css_height: css.css_height.floor(),
                    css_view_w: css.css_view_w.floor(),
                    css_view_h: css.css_view_h.floor(),
                    ..css
                };
                assert_eq!(
                    child_rect(&whole, w as f64, h as f64),
                    (0, 0, w, h),
                    "scale {scale}"
                );
            }
        }
    }

    #[test]
    fn a_letterboxed_box_keeps_its_place() {
        let css = MpvGeometry {
            css_left: 100.0,
            css_top: 50.0,
            css_width: 640.0,
            css_height: 360.0,
            css_view_w: 1280.0,
            css_view_h: 720.0,
        };
        assert_eq!(child_rect(&css, 1280.0, 720.0), (100, 50, 640, 360));
        assert_eq!(child_rect(&css, 1600.0, 900.0), (125, 63, 800, 450));
        assert_eq!(child_rect(&css, 2560.0, 1440.0), (200, 100, 1280, 720));
    }

    #[test]
    fn boxes_that_touch_leave_no_gap_and_no_overlap() {
        for scale in [1.0, 1.25, 1.5, 1.75, 2.0] {
            let (w, h) = (1601.0, 901.0);
            let view = at_scale(w, h, scale);
            for step in 0..200 {
                let edge = 300.0 + f64::from(step) * 0.1;
                let left = MpvGeometry {
                    css_width: edge,
                    ..view
                };
                let right = MpvGeometry {
                    css_left: edge,
                    css_width: view.css_view_w - edge,
                    ..view
                };
                let (lx, _, lw, _) = child_rect(&left, w, h);
                let (rx, _, rw, _) = child_rect(&right, w, h);
                assert_eq!(
                    (lx, lx + lw, rx + rw),
                    (0, rx, 1601),
                    "scale {scale}, edge {edge}"
                );
            }
        }
    }

    #[test]
    fn broken_sizes_still_give_a_box_inside_the_window() {
        let good = at_scale(1280.0, 720.0, 1.0);
        let bad = [0.0, -50.0, f64::NAN, f64::INFINITY, f64::NEG_INFINITY, 1e12];
        for value in bad {
            for css in [
                MpvGeometry {
                    css_left: value,
                    ..good
                },
                MpvGeometry {
                    css_top: value,
                    ..good
                },
                MpvGeometry {
                    css_width: value,
                    ..good
                },
                MpvGeometry {
                    css_height: value,
                    ..good
                },
                MpvGeometry {
                    css_view_w: value,
                    ..good
                },
                MpvGeometry {
                    css_view_h: value,
                    ..good
                },
            ] {
                for (w, h) in [(1280.0, 720.0), (1.0, 1.0)] {
                    let (x, y, cw, ch) = child_rect(&css, w, h);
                    assert!(cw >= 1 && ch >= 1, "{css:?}");
                    assert!(x >= 0 && y >= 0, "{css:?}");
                    assert!(
                        x + cw <= w as i32 && y + ch <= h as i32,
                        "{css:?} {x} {y} {cw} {ch}"
                    );
                }
            }
        }
        for client in [0.0, -3.0, f64::NAN] {
            assert_eq!(child_rect(&good, client, client), (0, 0, 1, 1));
        }
    }
}
