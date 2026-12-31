//! Who opens links of a kind (`harbor://`, `stremio://`) on Windows, where another app may
//! want the same ones: the original Harbor claims `harbor://` each time it starts, and Stremio
//! owns `stremio://`. Only decides; `windows_shell/links.rs` reads and writes the registry.

use std::path::{Path, PathBuf};

/// What the person said about a kind of link in Settings.
#[derive(Debug, Clone, Copy, PartialEq)]
pub(crate) enum Choice {
    /// Nothing: Loaf takes the links while no other app has them. Not said of Stremio's, which
    /// Loaf only takes when asked to.
    Unsaid,
    Take,
    Leave,
}

impl Choice {
    pub(crate) fn read(scheme: &str, saved: Option<&str>) -> Self {
        match (scheme, saved) {
            // Where MyAnimeList's sign-in returns, and links no other app has.
            ("harbor-mac" | "loaf", _) | (_, Some("on")) => Self::Take,
            ("stremio", _) | (_, Some("off")) => Self::Leave,
            _ => Self::Unsaid,
        }
    }
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub(crate) enum Holder {
    Nobody,
    Us,
    Other,
}

#[derive(Debug, Clone, Copy, PartialEq)]
pub(crate) enum Step {
    Nothing,
    Claim,
    GiveBack,
}

/// The program a handler's command starts: `"C:\a b\c.exe" "%1"` or `C:\c.exe %1`.
fn program(command: &str) -> Option<PathBuf> {
    let command = command.trim();
    let path = match command.strip_prefix('"') {
        Some(quoted) => quoted.split('"').next()?,
        None => {
            let end = command.to_ascii_lowercase().find(".exe")? + ".exe".len();
            &command[..end]
        }
    };
    (!path.is_empty()).then(|| PathBuf::from(path))
}

/// The original Harbor leaves its entry behind when it is uninstalled, so a handler whose program
/// is gone holds nothing. `is_gone` must be sure: a drive that is not plugged in is not gone.
pub(crate) fn holder(
    command: Option<&str>,
    our_exe: &Path,
    is_gone: impl Fn(&Path) -> bool,
) -> Holder {
    let Some(command) = command.filter(|text| !text.trim().is_empty()) else {
        return Holder::Nobody;
    };
    let Some(exe) = program(command) else {
        return Holder::Other;
    };
    let same = |a: &Path, b: &Path| {
        a.to_string_lossy().to_lowercase() == b.to_string_lossy().to_lowercase()
    };
    if same(&exe, our_exe) {
        Holder::Us
    } else if is_gone(&exe) {
        Holder::Nobody
    } else {
        Holder::Other
    }
}

pub(crate) fn at_start(choice: Choice, holder: Holder) -> Step {
    match (choice, holder) {
        (Choice::Take, Holder::Nobody | Holder::Other) => Step::Claim,
        (Choice::Unsaid, Holder::Nobody) => Step::Claim,
        (Choice::Leave, Holder::Us) => Step::GiveBack,
        _ => Step::Nothing,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const OURS: &str = r"C:\Users\Zoë\AppData\Local\Harbor for Windows\harbor-windows.exe";
    const THEIRS: &str = r"C:\Users\Zoë\AppData\Local\Harbor\harbor.exe";

    fn held(command: Option<&str>, gone: bool) -> Holder {
        holder(command, Path::new(OURS), |_| gone)
    }

    #[test]
    fn a_handler_is_told_by_its_program() {
        assert_eq!(held(None, false), Holder::Nobody);
        assert_eq!(held(Some("  "), false), Holder::Nobody);
        assert_eq!(held(Some(&format!("\"{OURS}\" \"%1\"")), false), Holder::Us);
        assert_eq!(
            held(Some(&format!("\"{}\" \"%1\"", OURS.to_uppercase())), false),
            Holder::Us
        );
        assert_eq!(
            held(Some(&format!("\"{THEIRS}\" \"%1\"")), false),
            Holder::Other
        );
        assert_eq!(
            held(Some(r"C:\Program Files\Stremio\stremio.EXE %1"), false),
            Holder::Other
        );
    }

    #[test]
    fn a_handler_whose_program_is_gone_holds_nothing_and_an_odd_one_is_left_alone() {
        assert_eq!(
            held(Some(&format!("\"{THEIRS}\" \"%1\"")), true),
            Holder::Nobody
        );
        assert_eq!(held(Some("rundll32 something,%1"), true), Holder::Other);
        // Ours stays ours whatever the disk says.
        assert_eq!(held(Some(&format!("\"{OURS}\" \"%1\"")), true), Holder::Us);
    }

    #[test]
    fn unasked_only_free_links_are_taken() {
        assert_eq!(at_start(Choice::Unsaid, Holder::Nobody), Step::Claim);
        assert_eq!(at_start(Choice::Unsaid, Holder::Other), Step::Nothing);
        assert_eq!(at_start(Choice::Unsaid, Holder::Us), Step::Nothing);
    }

    #[test]
    fn what_the_person_chose_holds_at_every_start() {
        assert_eq!(at_start(Choice::Take, Holder::Other), Step::Claim);
        assert_eq!(at_start(Choice::Take, Holder::Nobody), Step::Claim);
        assert_eq!(at_start(Choice::Take, Holder::Us), Step::Nothing);
        assert_eq!(at_start(Choice::Leave, Holder::Us), Step::GiveBack);
        for other in [Holder::Nobody, Holder::Other] {
            assert_eq!(at_start(Choice::Leave, other), Step::Nothing);
        }
    }

    #[test]
    fn a_saved_choice_is_read_and_anything_else_counts_as_unsaid() {
        assert_eq!(Choice::read("harbor", Some("on")), Choice::Take);
        assert_eq!(Choice::read("harbor", Some("off")), Choice::Leave);
        for saved in [None, Some("maybe")] {
            assert_eq!(Choice::read("harbor", saved), Choice::Unsaid);
        }
    }

    #[test]
    fn stremio_links_are_only_taken_when_asked_and_the_own_links_always() {
        assert_eq!(Choice::read("stremio", Some("on")), Choice::Take);
        for saved in [None, Some("off"), Some("maybe")] {
            let choice = Choice::read("stremio", saved);
            assert_eq!(at_start(choice, Holder::Nobody), Step::Nothing);
            assert_eq!(at_start(choice, Holder::Other), Step::Nothing);
            assert_eq!(Choice::read("harbor-mac", saved), Choice::Take);
            assert_eq!(Choice::read("loaf", saved), Choice::Take);
        }
    }
}
