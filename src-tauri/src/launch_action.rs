//! What an entry of the taskbar menu asks for. Windows starts Harbor again with an argument
//! for it; a Harbor that is already running gets the argument from the second one.

use serde::{Deserialize, Serialize};

const ACTION: &str = "--harbor-action=";
const PROFILE: &str = "--harbor-profile=";
/// Ids are short; anything longer did not come from the menu.
const ID_LIMIT: usize = 300;

#[derive(Debug, Clone, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub(crate) struct LaunchAction {
    pub action: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub id: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub profile_id: Option<String>,
}

impl LaunchAction {
    pub(crate) fn plain(action: &str) -> Self {
        Self {
            action: action.to_string(),
            id: None,
            profile_id: None,
        }
    }

    pub(crate) fn resume(id: &str, profile_id: Option<&str>) -> Self {
        Self {
            action: "resume".to_string(),
            id: Some(id.to_string()),
            profile_id: profile_id.map(str::to_string),
        }
    }

    /// The arguments that say this. Ids are escaped, so nothing in one can end the argument
    /// or start another.
    pub(crate) fn arguments(&self) -> String {
        let mut line = format!("{ACTION}{}", self.action);
        if let Some(id) = &self.id {
            line.push(':');
            line.push_str(&escape(id));
        }
        if let Some(profile) = &self.profile_id {
            line.push_str(&format!(" {PROFILE}{}", escape(profile)));
        }
        line
    }

    /// The action among a launch's arguments. Anything but what the menu writes is refused.
    pub(crate) fn from_args<S: AsRef<str>>(args: &[S]) -> Option<Self> {
        let value = |prefix: &str| {
            let mut found = args
                .iter()
                .filter_map(|arg| arg.as_ref().strip_prefix(prefix));
            let first = found.next();
            // Two of a kind are not from the menu.
            first.filter(|_| found.next().is_none())
        };
        match value(ACTION)? {
            action @ ("search" | "settings") => Some(Self::plain(action)),
            action => {
                let id = unescape(action.strip_prefix("resume:")?)?;
                let profile = value(PROFILE).and_then(unescape);
                Some(Self::resume(&id, profile.as_deref()))
            }
        }
    }
}

fn escape(text: &str) -> String {
    url::form_urlencoded::byte_serialize(text.as_bytes()).collect()
}

/// Gives nothing back unless `escape` would write it the same way.
fn unescape(text: &str) -> Option<String> {
    if text.contains(['&', '=']) {
        return None;
    }
    let (plain, _) = url::form_urlencoded::parse(text.as_bytes()).next()?;
    let sound = !plain.is_empty()
        && plain.len() <= ID_LIMIT
        && !plain.chars().any(char::is_control)
        && escape(&plain) == text;
    sound.then(|| plain.into_owned())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parse(args: &[&str]) -> Option<LaunchAction> {
        LaunchAction::from_args(args)
    }

    #[test]
    fn what_the_menu_writes_is_read_back() {
        for id in [
            "tt0903747",
            "kitsu:7442",
            "Фильм №1 \"a b\" --x=1&y",
            r"C:\a\b",
        ] {
            for profile in [None, Some("default"), Some("p 2/é")] {
                let action = LaunchAction::resume(id, profile);
                let line = action.arguments();
                let args: Vec<&str> = line.split(' ').collect();
                assert_eq!(LaunchAction::from_args(&args), Some(action), "{line}");
            }
        }
        for name in ["search", "settings"] {
            let action = LaunchAction::plain(name);
            assert_eq!(parse(&[&action.arguments()]), Some(action));
        }
    }

    #[test]
    fn the_action_is_found_among_other_arguments() {
        let args = [
            r"C:\Harbor\harbor.exe",
            "--harbor-action=search",
            "harbor://x",
        ];
        assert_eq!(parse(&args), Some(LaunchAction::plain("search")));
    }

    #[test]
    fn anything_else_is_refused() {
        let long = format!("--harbor-action=resume:{}", "a".repeat(ID_LIMIT + 1));
        for args in [
            &[][..],
            &["harbor.exe", "movie.mkv"],
            &["--harbor-action"],
            &["--harbor-action="],
            &["--harbor-action=quit"],
            &["--harbor-action=Search"],
            &["--harbor-action=search "],
            &["--harbor-action=search:tt1"],
            &["--harbor-action=resume"],
            &["--harbor-action=resume:"],
            &["--harbor-action=resume:a b"],
            &["--harbor-action=resume:a%0Ab"],
            &["--harbor-action=resume:a&b=c"],
            &["--harbor-action=resume:%zz"],
            &[long.as_str()],
            &["--harbor-action=search", "--harbor-action=settings"],
            &["x--harbor-action=search"],
        ] {
            assert_eq!(parse(args), None, "{args:?}");
        }
    }

    #[test]
    fn a_broken_profile_is_left_out() {
        assert_eq!(
            parse(&["--harbor-action=resume:tt1", "--harbor-profile=a b"]),
            Some(LaunchAction::resume("tt1", None))
        );
    }
}
