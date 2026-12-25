//! Between the loading screen and the film there may be black for a moment: the loading screen
//! is black itself and goes when mpv says that the first frame is there, which is a little
//! before Windows shows that frame. Anything earlier or longer is a fault.

/// From mpv's word on. The loading screen's own fade takes 300 ms of it.
const LONGEST_MS: u128 = 500;

/// `looks` are when the window was looked at and whether it was black. Answers whether that is
/// as it should be, and how long the black was.
pub(super) fn judge(looks: &[(u128, bool)], first_frame: Option<u128>) -> (bool, String) {
    let black: Vec<u128> = looks
        .iter()
        .filter(|(_, b)| *b)
        .map(|(ms, _)| *ms)
        .collect();
    let (Some(start), Some(end)) = (black.first(), black.last()) else {
        return (true, format!("{} looks, never black", looks.len()));
    };
    let fine = first_frame.is_some_and(|at| *start >= at && *end <= at + LONGEST_MS);
    let gone = looks.iter().map(|(ms, _)| *ms).find(|ms| ms > end);
    let how_long = match (first_frame, gone) {
        (_, None) => "and never gone".to_string(),
        (None, _) => "without a first frame".to_string(),
        (Some(at), Some(gone)) if gone >= at => {
            format!("gone {} ms after the first frame", gone - at)
        }
        (Some(at), Some(gone)) => format!("gone {} ms before the first frame", at - gone),
    };
    (
        fine,
        format!("{} looks, black at {black:?}, {how_long}", looks.len()),
    )
}

#[cfg(test)]
mod tests {
    use super::*;

    fn fine(looks: &[(u128, bool)], first_frame: Option<u128>) -> bool {
        judge(looks, first_frame).0
    }

    #[test]
    fn black_for_a_moment_after_the_first_frame_is_the_hand_over() {
        let looks = [(3243, false), (3393, true), (3554, false)];
        let (fine, detail) = judge(&looks, Some(3250));
        assert!(fine);
        assert_eq!(
            detail,
            "3 looks, black at [3393], gone 304 ms after the first frame"
        );
        assert!(judge(&[(100, false), (3400, false)], Some(3250)).0);
    }

    #[test]
    fn black_before_the_first_frame_is_a_fault() {
        assert!(!fine(&[(3249, true), (3400, false)], Some(3250)));
        assert!(!fine(
            &[(900, true), (3300, true), (3400, false)],
            Some(3250)
        ));
        assert!(!fine(&[(900, true)], None));
    }

    #[test]
    fn black_that_stays_is_a_fault() {
        assert!(fine(
            &[(3300, true), (3750, true), (3900, false)],
            Some(3250)
        ));
        assert!(!fine(
            &[(3300, true), (3751, true), (3900, false)],
            Some(3250)
        ));
        let (fine, detail) = judge(&[(3300, true), (6000, true)], Some(3250));
        assert!(!fine);
        assert!(detail.contains("never gone"), "{detail}");
    }
}
