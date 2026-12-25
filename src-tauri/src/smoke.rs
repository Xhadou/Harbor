//! A run that plays a clip under the page and photographs the real window, so that a machine
//! without a person in front of it can tell whether the picture shows through. Only in debug
//! builds with the `smoke` feature (lib.rs); scripts/windows-smoke.mjs judges what it writes.

#[cfg(all(windows, feature = "smoke"))]
mod begin;
#[cfg(all(windows, feature = "smoke"))]
mod hands;
mod pixels;
#[cfg(all(windows, feature = "smoke"))]
mod places;
mod requests;
#[cfg(all(windows, feature = "smoke"))]
mod run;
#[cfg(all(windows, feature = "smoke"))]
mod update;

use std::path::PathBuf;

/// Each run looks for its own arguments and does nothing without them.
#[cfg(all(windows, feature = "smoke"))]
pub(crate) fn start(app: &tauri::AppHandle) {
    run::start(app);
    update::start(app);
}

/// Something broken on purpose, to prove that the check notices.
#[derive(Debug, Clone, Copy, PartialEq)]
enum Fault {
    VideoHidden,
    VideoOnTop,
}

#[derive(Debug, Clone, Copy, Default, PartialEq)]
enum Part {
    /// The picture under the page, and the window's own buttons and edges (run.rs).
    #[default]
    Picture,
    /// Where the window goes (places.rs).
    Places,
    /// Only how the film begins (begin.rs), to be done many times over.
    Begin,
}

#[derive(Debug, PartialEq)]
struct Request {
    clip: PathBuf,
    out: PathBuf,
    fault: Option<Fault>,
    part: Part,
}

fn parse(args: impl IntoIterator<Item = String>) -> Result<Option<Request>, String> {
    let (mut clip, mut out, mut fault) = (None, None, None);
    let mut part = Part::default();
    for arg in args {
        if let Some(path) = arg.strip_prefix("--smoke=") {
            clip = Some(PathBuf::from(path));
        } else if let Some(path) = arg.strip_prefix("--smoke-out=") {
            out = Some(PathBuf::from(path));
        } else if arg == "--smoke-part=places" {
            part = Part::Places;
        } else if arg == "--smoke-part=begin" {
            part = Part::Begin;
        } else if let Some(name) = arg.strip_prefix("--smoke-fault=") {
            fault = Some(match name {
                "video-hidden" => Fault::VideoHidden,
                "video-on-top" => Fault::VideoOnTop,
                _ => return Err(format!("unknown fault {name}")),
            });
        }
    }
    match (clip, out) {
        (Some(clip), Some(out)) => Ok(Some(Request {
            clip,
            out,
            fault,
            part,
        })),
        (None, None) => Ok(None),
        _ => Err("--smoke and --smoke-out go together".to_string()),
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn parsed(args: &[&str]) -> Result<Option<Request>, String> {
        parse(args.iter().map(|arg| arg.to_string()))
    }

    #[test]
    fn a_normal_start_asks_for_nothing() {
        assert_eq!(parsed(&[]), Ok(None));
        assert_eq!(parsed(&["harbor://x", r"C:\Фильмы\a b.mkv"]), Ok(None));
    }

    #[test]
    fn a_run_names_its_clip_and_folder() {
        assert_eq!(
            parsed(&[
                "--smoke=a b.mp4",
                "--smoke-out=out",
                "--smoke-fault=video-hidden"
            ]),
            Ok(Some(Request {
                clip: "a b.mp4".into(),
                out: "out".into(),
                fault: Some(Fault::VideoHidden),
                part: Part::Picture,
            }))
        );
        let places = parsed(&["--smoke=a.mp4", "--smoke-out=b", "--smoke-part=places"]);
        assert_eq!(places.unwrap().unwrap().part, Part::Places);
        let begin = parsed(&["--smoke=a.mp4", "--smoke-out=b", "--smoke-part=begin"]);
        assert_eq!(begin.unwrap().unwrap().part, Part::Begin);
        assert!(parsed(&["--smoke=a.mp4"]).is_err());
        assert!(parsed(&["--smoke=a", "--smoke-out=b", "--smoke-fault=c"]).is_err());
    }
}
