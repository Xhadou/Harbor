mod support;

use std::io::{Read, Write};
use std::os::unix::fs::PermissionsExt;
use std::os::unix::net::UnixListener;
use std::sync::mpsc;
use std::time::Duration;

use serde_json::{json, Value};
use support::*;

/// Stands in for yt-dlp: writes the file it is asked for, or answers with a stream.
const YT_DLP: &str = r#"#!/bin/sh
echo run >> "$0.runs"
case "$*" in
  *fails*) echo "ERROR: [youtube] fails: Video unavailable" >&2; exit 1 ;;
esac
out=""
while [ $# -gt 0 ]; do
  if [ "$1" = "-o" ]; then out="$2"; fi
  shift
done
if [ -n "$out" ]; then
  head -c 4096 /dev/zero > "$out"
  echo 'HARBOR_TRAILER:{"title":"A fixture","duration":61.5,"height":720}'
else
  echo '{"url":"http://127.0.0.1:9/video.mp4","height":720,"ext":"mp4","vcodec":"avc1","acodec":"mp4a"}'
fi
"#;

fn runs() -> usize {
    std::fs::read_to_string(home().join("yt-dlp.runs"))
        .map(|text| text.lines().count())
        .unwrap_or(0)
}

#[test]
fn trailers_come_from_the_bundled_yt_dlp_once() {
    engine();
    let script = home().join("yt-dlp");
    std::fs::write(&script, YT_DLP).unwrap();
    std::fs::set_permissions(&script, std::fs::Permissions::from_mode(0o755)).unwrap();

    let ask = json!({ "videoId": "fixture0001", "quality": "720p" });
    let trailer = call("fetch_trailer", ask.clone()).unwrap();
    assert_eq!(trailer["title"], "A fixture");
    assert_eq!(trailer["quality"], "720p");
    assert_eq!(trailer["duration_seconds"], 61);
    assert_eq!(trailer["size_bytes"], 4096);
    let path = trailer["file_path"].as_str().unwrap();
    assert!(path.starts_with(home().to_str().unwrap()));
    let before = runs();
    assert_eq!(call("fetch_trailer", ask).unwrap(), trailer);
    assert_eq!(runs(), before, "the second answer is the cached file");

    let error = call("fetch_trailer", json!({ "videoId": "fails" })).unwrap_err();
    assert!(error.contains("could not resolve this video"), "{error}");
    assert!(call("fetch_trailer", json!({ "videoId": "../.." })).is_err());
    // What yt-dlp names has to be there and to be https.
    assert!(call(
        "resolve_youtube_stream",
        json!({ "videoId": "fixture0002" })
    )
    .is_err());
}

#[test]
fn thumbnails_arrive_as_events() {
    if !std::path::Path::new("/opt/homebrew/bin/mpv").exists() {
        eprintln!("skipped: no mpv");
        return;
    }
    engine();
    let film = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../Harbor/Tests/HarborPlayerTests/Fixtures/Test.Show.S01E02.mkv"
    );
    assert!(
        call("thumbs_spawn_eager", json!({})).is_err(),
        "no film yet"
    );
    let session = call("thumbs_set_url", json!({ "url": film })).unwrap();
    call("thumbs_spawn_eager", json!({})).unwrap();
    // The first call starts the work and may have nothing to show.
    call("thumbs_get", json!({ "timeSec": 20.0, "session": session })).unwrap();
    let ready = until("a thumbnail", 40, || {
        events("thumb-ready")
            .into_iter()
            .find(|event| event["bucket"] == 10 && event["uri"].is_string())
    });
    assert_eq!(ready["session"], session);
    let uri = ready["uri"].as_str().unwrap();
    assert!(uri.starts_with("data:image/jpeg;base64,") && uri.len() > 500);
    // Now it is there.
    let again = call("thumbs_get", json!({ "timeSec": 20.4, "session": session })).unwrap();
    assert_eq!(again, ready["uri"]);
    call("thumbs_stop", json!({})).unwrap();
}

fn frame(stream: &mut impl Read) -> Option<(u32, Value)> {
    let mut head = [0u8; 8];
    stream.read_exact(&mut head).ok()?;
    let op = u32::from_le_bytes(head[..4].try_into().unwrap());
    let mut body = vec![0u8; u32::from_le_bytes(head[4..].try_into().unwrap()) as usize];
    stream.read_exact(&mut body).ok()?;
    Some((op, serde_json::from_slice(&body).unwrap()))
}

#[test]
fn discord_shows_and_clears_what_plays() {
    engine();
    // The library looks for Discord's socket in TMPDIR, which is this test's own.
    let listener = UnixListener::bind(home().join("tmp/discord-ipc-0")).unwrap();
    let (tx, rx) = mpsc::channel();
    std::thread::spawn(move || {
        while let Ok((mut stream, _)) = listener.accept() {
            while let Some((op, body)) = frame(&mut stream) {
                let _ = tx.send((op, body));
                let answer = br#"{"cmd":"DISPATCH","evt":"READY","data":{}}"#;
                let mut reply = 1u32.to_le_bytes().to_vec();
                reply.extend((answer.len() as u32).to_le_bytes());
                reply.extend(answer);
                if stream.write_all(&reply).is_err() {
                    break;
                }
            }
        }
    });
    let next = || rx.recv_timeout(Duration::from_secs(10)).unwrap();

    call(
        "discord_set_presence",
        json!({ "p": { "details": "A fixture", "state": "S1 E2", "startTs": 1000, "endTs": 2000,
                       "posterUrl": "http://insecure.example/a.jpg",
                       "buttons": [{ "label": "Open", "url": "https://harbor.example" }] } }),
    )
    .unwrap();
    // Nothing is said before it is switched on.
    assert!(rx.recv_timeout(Duration::from_millis(1500)).is_err());
    call("discord_set_enabled", json!({ "on": true })).unwrap();
    assert_eq!(next().0, 0, "a handshake first");
    let activity = next().1["args"]["activity"].clone();
    assert_eq!(activity["details"], "A fixture");
    assert_eq!(activity["timestamps"]["end"], 2000);
    assert_eq!(activity["buttons"][0]["label"], "Open");
    assert_eq!(activity["assets"]["large_image"], "harbor_logo");

    call("discord_clear", json!({})).unwrap();
    assert!(next().1["args"]["activity"].is_null());
    call("discord_set_enabled", json!({ "on": false })).unwrap();
}
