mod support;

use std::sync::{Arc, Mutex};

use axum::extract::State;
use axum::http::HeaderMap;
use axum::response::{IntoResponse, Redirect};
use axum::routing::get as on_get;
use axum::Router;
use serde_json::{json, Value};
use support::*;

type Seen = Arc<Mutex<Vec<HeaderMap>>>;

fn bytes(count: usize) -> Vec<u8> {
    (0..count).map(|i| (i * 7 % 251) as u8).collect()
}

/// A host that keeps the headers it was asked with.
fn recording(body: Vec<u8>) -> (String, Seen) {
    let seen = Seen::default();
    let router = Router::new()
        .route(
            "/video.mp4",
            on_get(
                move |State(seen): State<Seen>, headers: HeaderMap| async move {
                    seen.lock().unwrap().push(headers.clone());
                    ranged(&body, &headers)
                },
            ),
        )
        .with_state(seen.clone());
    (serve(router), seen)
}

fn register(args: Value) -> (String, String) {
    let answer = call("proxy_register", json!({ "args": args })).unwrap();
    (
        answer["session_id"].as_str().unwrap().to_string(),
        answer["url"].as_str().unwrap().to_string(),
    )
}

#[test]
fn proxy_passes_ranges_and_headers() {
    engine();
    let body = bytes(200_000);
    let (origin, seen) = recording(body.clone());
    let (session, url) = register(json!({
        "url": format!("{origin}/video.mp4"),
        "headers": { "Authorization": "Bearer fixture", "X-Fixture": "yes" },
    }));
    assert!(url.starts_with("http://127.0.0.1:"));

    let part = get(&url, Some("bytes=1000-1999"));
    assert_eq!(part.status, 206);
    assert_eq!(part.body, body[1000..2000]);
    assert_eq!(part.headers["content-range"], "bytes 1000-1999/200000");
    assert_eq!(get(&url, None).body, body);
    let asked = seen.lock().unwrap()[0].clone();
    assert_eq!(asked["authorization"], "Bearer fixture");
    assert_eq!(asked["x-fixture"], "yes");

    call("proxy_unregister", json!({ "sessionId": session })).unwrap();
    assert_eq!(get(&url, None).status, 404);
    // Nothing is idle yet.
    assert_eq!(call("proxy_gc_idle", json!({})), Ok(json!(0)));
}

#[test]
fn proxy_keeps_credentials_from_another_host() {
    engine();
    let (target, seen) = recording(bytes(5_000));
    let to = format!("{target}/video.mp4");
    let first = serve(Router::new().route(
        "/video.mp4",
        on_get(move || async move { Redirect::temporary(&to).into_response() }),
    ));
    let (_, url) = register(json!({
        "url": format!("{first}/video.mp4"),
        "headers": { "Authorization": "Bearer fixture", "Cookie": "a=b" },
    }));
    assert_eq!(get(&url, Some("bytes=0-9")).body, bytes(10));
    let asked = seen.lock().unwrap()[0].clone();
    assert!(!asked.contains_key("authorization") && !asked.contains_key("cookie"));
    assert_eq!(asked["range"], "bytes=0-9");
}

#[test]
fn proxy_serves_a_playlist_with_its_segments() {
    engine();
    let origin = serve(
        Router::new()
            .route(
                "/show/main.m3u8",
                on_get(|| async {
                    (
                        [("content-type", "application/vnd.apple.mpegurl")],
                        "#EXTM3U\n#EXTINF:2,\nseg/one.ts\n",
                    )
                }),
            )
            .route("/show/seg/one.ts", on_get(|| async { "segment one" })),
    );
    let (_, url) = register(json!({ "url": format!("{origin}/show/main.m3u8?t=1") }));
    assert!(url.contains("/main.m3u8?t=1"));
    let playlist = String::from_utf8(get(&url, None).body).unwrap();
    assert!(playlist.contains("seg/one.ts"));
    let segment = url.replace("main.m3u8?t=1", "seg/one.ts");
    assert_eq!(get(&segment, None).body, b"segment one");
}

#[test]
fn redirects_are_resolved_for_the_known_addons_only() {
    engine();
    let (origin, seen) = recording(bytes(10));
    let first = serve(Router::new().route(
        "/play",
        on_get(move || async move { Redirect::temporary(&format!("{origin}/video.mp4")) }),
    ));
    let answer = call(
        "resolve_playback_redirect",
        json!({ "url": format!("{first}/play") }),
    );
    assert_eq!(answer, Ok(Value::Null));
    assert!(seen.lock().unwrap().is_empty());
}

fn kinds(id: &str) -> Vec<String> {
    events("download")
        .iter()
        .filter(|event| event["id"] == id)
        .map(|event| event["event"]["kind"].as_str().unwrap().to_string())
        .collect()
}

#[test]
fn a_download_finishes_and_a_partial_one_goes_on() {
    engine();
    let body = bytes(900_000);
    let (origin, seen) = recording(body.clone());
    let url = format!("{origin}/video.mp4");
    let dest = home().join("downloads/show/full.mp4");
    call(
        "download_start",
        json!({ "id": "full", "url": url, "dest": dest }),
    )
    .unwrap();
    assert_eq!(std::fs::read(&dest).unwrap(), body);
    let kinds_seen = kinds("full");
    assert_eq!(kinds_seen.first().unwrap(), "started");
    assert_eq!(kinds_seen.last().unwrap(), "done");

    let dest = home().join("downloads/show/rest.mp4");
    let part = home().join("downloads/show/rest.mp4.part");
    std::fs::write(&part, &body[..300_000]).unwrap();
    call(
        "download_start",
        json!({ "id": "rest", "url": url, "dest": dest, "headers": { "X-Fixture": "yes" } }),
    )
    .unwrap();
    assert_eq!(std::fs::read(&dest).unwrap(), body);
    assert!(!part.exists());
    let last = seen.lock().unwrap().last().unwrap().clone();
    assert_eq!(last["range"], "bytes=300000-");
    assert_eq!(last["x-fixture"], "yes");
    let started = events("download")
        .into_iter()
        .find(|event| event["id"] == "rest")
        .unwrap();
    assert_eq!(started["event"]["resumed"], 300_000);
    assert_eq!(started["event"]["total"], 900_000);
}

#[test]
fn a_cancelled_download_keeps_its_part() {
    engine();
    let origin = serve(Router::new().route(
        "/slow.mp4",
        on_get(|| async {
            let chunks = futures::stream::unfold(0, |sent| async move {
                if sent > 0 {
                    tokio::time::sleep(std::time::Duration::from_millis(40)).await;
                }
                Some((Ok::<_, std::io::Error>(bytes(64 * 1024)), sent + 1))
            });
            axum::response::Response::builder()
                .header("content-type", "video/mp4")
                .body(axum::body::Body::from_stream(chunks))
                .unwrap()
        }),
    ));
    let dest = home().join("downloads/slow.mp4");
    let answer = begin(
        "download_start",
        json!({ "id": "slow", "url": format!("{origin}/slow.mp4"), "dest": dest }),
    );
    until("progress", 10, || {
        kinds("slow").contains(&"progress".into()).then_some(())
    });
    call("download_cancel", json!({ "id": "slow" })).unwrap();
    assert_eq!(
        answer
            .recv_timeout(std::time::Duration::from_secs(5))
            .unwrap(),
        Ok(Value::Null)
    );
    assert_eq!(kinds("slow").last().unwrap(), "canceled");
    assert!(!dest.exists());
    assert!(
        home()
            .join("downloads/slow.mp4.part")
            .metadata()
            .unwrap()
            .len()
            > 0
    );
}

#[test]
fn a_page_is_not_a_video_and_errors_hide_the_address() {
    engine();
    let page = "<html>sign in</html>".repeat(10_000);
    let origin = serve(Router::new().route(
        "/page.mp4",
        on_get(move || async move { axum::response::Html(page) }),
    ));
    let dest = home().join("downloads/page.mp4");
    let error = call(
        "download_start",
        json!({ "id": "page", "url": format!("{origin}/page.mp4"), "dest": dest }),
    )
    .unwrap_err();
    assert!(error.contains("not the video"));
    assert!(!dest.exists());

    // Nothing listens there.
    let error = call(
        "download_start",
        json!({ "id": "none", "url": "http://127.0.0.1:9/dl/s3cr3tpath.mp4?token=abc123def456",
                "dest": dest }),
    )
    .unwrap_err();
    assert!(!error.contains("s3cr3tpath") && !error.contains("abc123def456"));
}

#[test]
fn only_the_chosen_file_is_deleted() {
    engine();
    let dir = home().join("downloads/delete");
    std::fs::create_dir_all(dir.join("folder")).unwrap();
    let file = dir.join("one.mp4");
    std::fs::write(&file, b"one").unwrap();
    let link = dir.join("link.mp4");
    std::os::unix::fs::symlink(&file, &link).unwrap();

    let info = call("download_file_info", json!({ "path": file })).unwrap();
    assert_eq!(info["exists"], true);
    assert_eq!(info["isFile"], true);
    let canonical = info["canonicalPath"].clone();

    let refused = |args: Value| call("download_delete_file", args).unwrap_err();
    assert!(refused(json!({ "path": dir.join("folder") })).contains("regular"));
    assert!(refused(json!({ "path": link })).contains("regular"));
    assert!(refused(json!({ "path": "one.mp4" })).contains("absolute"));
    assert!(refused(json!({ "path": file, "protectedPaths": [link] })).contains("used by playback"));
    assert!(
        refused(json!({ "path": file, "expectedCanonicalPath": "/other" })).contains("changed")
    );
    assert!(file.exists());

    call(
        "download_delete_file",
        json!({ "path": file, "expectedCanonicalPath": canonical }),
    )
    .unwrap();
    assert!(!file.exists());
    let info = call("download_file_info", json!({ "path": file })).unwrap();
    assert_eq!(info["exists"], false);
    assert_eq!(
        call("harbor_download_dir", json!({})),
        Ok(json!(home().join("downloads")))
    );
}
