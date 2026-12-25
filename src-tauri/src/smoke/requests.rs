//! Reads what `powercfg /requests` prints: a heading for each kind of request and under it the
//! programs that make one.

/// Whether `program` keeps this kind of thing awake. `None` if the heading isn't there at all,
/// which says that the list was not understood.
pub(super) fn listed(list: &str, heading: &str, program: &str) -> Option<bool> {
    let mut lines = list.lines().map(str::trim);
    lines.find(|line| *line == heading)?;
    let ending = format!("\\{program}").to_lowercase();
    Some(
        lines
            .take_while(|line| line.is_empty() || !is_heading(line))
            .any(|line| line.starts_with("[PROCESS]") && line.to_lowercase().ends_with(&ending)),
    )
}

fn is_heading(line: &str) -> bool {
    line.strip_suffix(':')
        .is_some_and(|word| !word.is_empty() && word.chars().all(|c| c.is_ascii_uppercase()))
}

#[cfg(test)]
mod tests {
    use super::*;

    const PLAYING: &str = "DISPLAY:\r\n[PROCESS] \\Device\\HarddiskVolume3\\app\\harbor.exe\r\n\r\nSYSTEM:\r\n[DRIVER] Audio device\r\n[PROCESS] \\Device\\HarddiskVolume3\\app\\Harbor.exe\r\n\r\nAWAYMODE:\r\nNone.\r\n";
    const ANOTHER: &str = "DISPLAY:\r\nNone.\r\n\r\nSYSTEM:\r\n[PROCESS] \\Device\\HarddiskVolume3\\app\\not-harbor.exe\r\n\r\nAWAYMODE:\r\n[PROCESS] \\Device\\HarddiskVolume3\\app\\harbor.exe\r\n";

    #[test]
    fn a_program_is_found_under_its_own_heading_only() {
        assert_eq!(listed(PLAYING, "DISPLAY:", "harbor.exe"), Some(true));
        assert_eq!(listed(PLAYING, "SYSTEM:", "harbor.exe"), Some(true));
        assert_eq!(listed(PLAYING, "AWAYMODE:", "harbor.exe"), Some(false));
        assert_eq!(listed(ANOTHER, "DISPLAY:", "harbor.exe"), Some(false));
        assert_eq!(listed(ANOTHER, "SYSTEM:", "harbor.exe"), Some(false));
    }

    #[test]
    fn a_list_in_another_form_is_not_taken_for_an_empty_one() {
        assert_eq!(listed("", "DISPLAY:", "harbor.exe"), None);
        assert_eq!(listed("Access denied", "SYSTEM:", "harbor.exe"), None);
    }
}
