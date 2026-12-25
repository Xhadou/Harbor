//! What a photograph of the window shows. The clip is a moving pattern inside a green frame
//! and is stretched over the whole window; the page draws one orange bar on top of it.

/// The bar in the page, in CSS pixels: 40 from the bottom, 48 high, a tenth free on each side.
pub(super) const BAR_BOTTOM: f64 = 40.0;
pub(super) const BAR_HEIGHT: f64 = 48.0;
pub(super) const BAR_MARGIN: f64 = 0.1;
pub(super) const BAR_COLOUR: [u8; 3] = [255, 106, 0];

/// Rows from the top, three bytes a pixel: red, green, blue.
pub(super) struct Photo {
    pub width: usize,
    pub height: usize,
    pub rgb: Vec<u8>,
}

#[derive(Debug, Clone, Copy, serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub(super) struct Findings {
    /// Average brightness of the middle, 0 to 255.
    pub frame_mean: f64,
    /// How much the middle differs from one flat colour (standard deviation).
    pub frame_spread: f64,
    /// Average change of the middle between two photographs.
    pub frame_motion: f64,
    /// The bar's own colour fills the place where the page draws it.
    pub controls_visible: bool,
    /// How many of the window's four edges show the clip's green frame.
    pub green_edges: usize,
}

struct Area {
    left: usize,
    top: usize,
    right: usize,
    bottom: usize,
}

impl Photo {
    fn area(&self, left: f64, top: f64, right: f64, bottom: f64) -> Area {
        let at = |share: f64, size: usize| ((share * size as f64) as usize).min(size);
        Area {
            left: at(left, self.width),
            top: at(top, self.height),
            right: at(right, self.width),
            bottom: at(bottom, self.height),
        }
    }

    fn pixels<'a>(&'a self, area: &Area) -> impl Iterator<Item = [u8; 3]> + 'a {
        let (left, right) = (area.left, area.right);
        (area.top..area.bottom).flat_map(move |y| {
            (left..right).map(move |x| {
                let at = (y * self.width + x) * 3;
                [self.rgb[at], self.rgb[at + 1], self.rgb[at + 2]]
            })
        })
    }

    fn share(&self, area: &Area, matches: impl Fn([u8; 3]) -> bool) -> f64 {
        let (mut hits, mut all) = (0usize, 0usize);
        for pixel in self.pixels(area) {
            all += 1;
            hits += usize::from(matches(pixel));
        }
        if all == 0 {
            return 0.0;
        }
        hits as f64 / all as f64
    }

    fn bar(&self, scale: f64) -> Area {
        // Two pixels short of its edges, which may be blended.
        let inset = 2.0;
        let bottom = self.height as f64 - BAR_BOTTOM * scale;
        Area {
            left: (self.width as f64 * BAR_MARGIN + inset).max(0.0) as usize,
            top: (bottom - BAR_HEIGHT * scale + inset).max(0.0) as usize,
            right: (self.width as f64 * (1.0 - BAR_MARGIN) - inset).max(0.0) as usize,
            bottom: (bottom - inset).max(0.0) as usize,
        }
    }

    /// Thin strips just inside each edge, clear of the corners and of the page's own bar.
    fn green_edges(&self) -> usize {
        let green = |[r, g, b]: [u8; 3]| g > 140 && r < 110 && b < 110;
        [
            self.area(0.2, 0.004, 0.8, 0.02),
            self.area(0.2, 0.98, 0.8, 0.996),
            self.area(0.003, 0.2, 0.012, 0.8),
            self.area(0.988, 0.2, 0.997, 0.8),
        ]
        .iter()
        .filter(|edge| self.share(edge, green) > 0.9)
        .count()
    }
}

fn brightness([r, g, b]: [u8; 3]) -> f64 {
    0.299 * f64::from(r) + 0.587 * f64::from(g) + 0.114 * f64::from(b)
}

/// Compares two photographs of the same window taken a moment apart.
pub(super) fn study(first: &Photo, second: &Photo, scale: f64) -> Findings {
    let middle = second.area(0.25, 0.25, 0.75, 0.65);
    let seen: Vec<f64> = second.pixels(&middle).map(brightness).collect();
    let count = seen.len().max(1) as f64;
    let mean = seen.iter().sum::<f64>() / count;
    let spread = (seen.iter().map(|v| (v - mean).powi(2)).sum::<f64>() / count).sqrt();
    let same_size = first.width == second.width && first.height == second.height;
    let motion = if same_size {
        first
            .pixels(&middle)
            .zip(second.pixels(&middle))
            .map(|(a, b)| (0..3).map(|i| f64::from(a[i].abs_diff(b[i]))).sum::<f64>() / 3.0)
            .sum::<f64>()
            / count
    } else {
        0.0
    };
    let orange = |pixel: [u8; 3]| (0..3).all(|i| pixel[i].abs_diff(BAR_COLOUR[i]) <= 12);
    Findings {
        frame_mean: mean,
        frame_spread: spread,
        frame_motion: motion,
        controls_visible: second.share(&second.bar(scale), orange) > 0.98,
        green_edges: second.green_edges(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const WIDTH: usize = 400;
    const HEIGHT: usize = 300;

    /// The window as it should look, with the pattern moved along by `step`.
    fn playing(step: usize) -> Photo {
        let mut rgb = Vec::with_capacity(WIDTH * HEIGHT * 3);
        for y in 0..HEIGHT {
            for x in 0..WIDTH {
                let frame = x < 12 || y < 12 || x >= WIDTH - 12 || y >= HEIGHT - 12;
                let bar = (212..260).contains(&y) && (40..360).contains(&x);
                rgb.extend(if bar {
                    BAR_COLOUR
                } else if frame {
                    [10, 200, 12]
                } else if (x + step) / 20 % 2 == 0 {
                    [230, 30, 30]
                } else {
                    [40, 40, 220]
                });
            }
        }
        Photo {
            width: WIDTH,
            height: HEIGHT,
            rgb,
        }
    }

    fn flat(colour: [u8; 3]) -> Photo {
        Photo {
            width: WIDTH,
            height: HEIGHT,
            rgb: colour.repeat(WIDTH * HEIGHT),
        }
    }

    #[test]
    fn the_picture_with_controls_on_it_is_recognised() {
        let found = study(&playing(0), &playing(20), 1.0);
        assert!(found.frame_mean > 40.0 && found.frame_spread > 10.0);
        assert!(found.frame_motion > 5.0);
        assert!(found.controls_visible);
        assert_eq!(found.green_edges, 4);
    }

    #[test]
    fn a_black_window_shows_none_of_it() {
        let found = study(&flat([0; 3]), &flat([0; 3]), 1.0);
        assert_eq!(found.frame_mean, 0.0);
        assert_eq!(found.frame_spread, 0.0);
        assert_eq!(found.frame_motion, 0.0);
        assert!(!found.controls_visible);
        assert_eq!(found.green_edges, 0);
    }

    #[test]
    fn a_still_picture_has_no_motion() {
        assert_eq!(study(&playing(0), &playing(0), 1.0).frame_motion, 0.0);
    }

    #[test]
    fn a_picture_that_stops_short_of_an_edge_is_noticed() {
        let mut photo = playing(0);
        for y in 0..HEIGHT {
            let from = (y * WIDTH + WIDTH - 8) * 3;
            photo.rgb[from..from + 24].fill(0);
        }
        assert_eq!(study(&playing(0), &photo, 1.0).green_edges, 3);
    }

    #[test]
    fn a_bar_in_the_wrong_place_does_not_count() {
        assert!(!study(&playing(0), &playing(0), 1.5).controls_visible);
    }
}
