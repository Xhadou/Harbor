mod support;

use std::path::PathBuf;
use std::process::Command;

use serde_json::{json, Value};
use support::*;

const RATE: usize = 16_000;
const SECONDS: usize = 240;

/// Something that talks: a tone in syllables, from cue to cue over a quiet room.
fn film() -> (PathBuf, Vec<[f32; 2]>) {
    let mut seed = 7u32;
    let mut random = move || {
        seed = seed.wrapping_mul(1_664_525).wrapping_add(1_013_904_223);
        (seed >> 8) as f32 / (1u32 << 24) as f32
    };
    let mut cues = Vec::new();
    let mut at = 6.0;
    while at < SECONDS as f32 - 8.0 {
        let end = at + 1.2 + 2.4 * random();
        cues.push([at, end]);
        at = end + 0.5 + 6.0 * random().powi(2);
    }
    let samples: Vec<i16> = (0..RATE * SECONDS)
        .map(|i| {
            let t = i as f32 / RATE as f32;
            let room = (random() - 0.5) * 60.0;
            if !cues.iter().any(|cue| (cue[0]..cue[1]).contains(&t)) {
                return room as i16;
            }
            let syllable = 0.5 * (1.0 + (t * 4.0 * std::f32::consts::TAU).sin());
            let voice: f32 = (1..5)
                .map(|n| (t * 150.0 * n as f32 * std::f32::consts::TAU).sin())
                .sum();
            (voice * syllable * 1_600.0 + room) as i16
        })
        .collect();
    let path = home().join("film.wav");
    let bytes: Vec<u8> = samples.iter().flat_map(|s| s.to_le_bytes()).collect();
    let mut wav = Vec::with_capacity(44 + bytes.len());
    wav.extend(b"RIFF");
    wav.extend((36 + bytes.len() as u32).to_le_bytes());
    wav.extend(b"WAVEfmt ");
    wav.extend(16u32.to_le_bytes());
    wav.extend([1u8, 0, 1, 0]);
    wav.extend((RATE as u32).to_le_bytes());
    wav.extend((RATE as u32 * 2).to_le_bytes());
    wav.extend([2u8, 0, 16, 0]);
    wav.extend(b"data");
    wav.extend((bytes.len() as u32).to_le_bytes());
    wav.extend(bytes);
    std::fs::write(&path, wav).unwrap();
    (path, cues)
}

fn has_ffmpeg() -> bool {
    Command::new("ffmpeg").arg("-version").output().is_ok()
}

#[test]
fn a_late_subtitle_is_moved_to_the_speech() {
    engine();
    if !has_ffmpeg() {
        return;
    }
    let (film, cues) = film();
    let late: Vec<[f32; 2]> = cues.iter().map(|cue| [cue[0] + 2.7, cue[1] + 2.7]).collect();
    let ask = json!({ "url": film, "cues": late, "durationSec": SECONDS, "reportFailures": true });
    let fit = call("sync_subtitle", ask).unwrap();
    let offset = fit["offsetSec"].as_f64().unwrap();
    assert!((offset + 2.7).abs() < 0.2, "{fit}");
    assert!((fit["ratio"].as_f64().unwrap() - 1.0).abs() < 0.001, "{fit}");

    let score = |offset: f64| -> Value {
        let transform = json!({ "kind": "affine", "offsetSec": offset, "ratio": 1.0 });
        let ask = json!({ "url": film, "cues": late, "durationSec": SECONDS, "transform": transform });
        call("subsync_score_transform", ask).unwrap()
    };
    let (moved, left) = (score(-2.7), score(0.0));
    assert!(moved["ncc"].as_f64() > left["ncc"].as_f64(), "{moved} {left}");
}

#[test]
fn addresses_in_the_home_network_are_refused() {
    engine();
    let ask = json!({ "url": "http://192.168.1.4/film.mkv", "cues": [[1, 2], [3, 4], [5, 6], [7, 8]],
        "durationSec": 600, "transform": { "kind": "affine", "offsetSec": 0.0, "ratio": 1.0 } });
    if has_ffmpeg() {
        assert_eq!(call("subsync_score_transform", ask), Err("internal-ip-blocked".into()));
    }
    let language = json!({ "language": "fr" });
    assert_eq!(call("moonshine_model_status", language), Err("moonshine-language-unsupported".into()));
}
