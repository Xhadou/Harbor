mod support;

use std::sync::{Arc, Mutex};

use axum::extract::State;
use axum::http::{HeaderMap, StatusCode, Uri};
use axum::response::IntoResponse;
use axum::Router;
use serde_json::{json, Value};
use support::*;

/// What a fake receiver was asked: "METHOD path?query", the SOAPAction and the body.
type Asked = Arc<Mutex<Vec<(String, String, String)>>>;
type Device = (Asked, fn(&str, &str) -> (u16, String));

fn device(answer: fn(&str, &str) -> (u16, String)) -> (String, Asked) {
    async fn handle(
        State((asked, answer)): State<Device>,
        method: axum::http::Method,
        uri: Uri,
        headers: HeaderMap,
        body: String,
    ) -> impl IntoResponse {
        let action = headers
            .get("soapaction")
            .and_then(|value| value.to_str().ok())
            .and_then(|value| value.trim_matches('"').split_once('#'))
            .map(|(_, action)| action.to_string())
            .unwrap_or_default();
        let line = format!("{method} {uri}");
        let (status, text) = answer(&line, &action);
        asked.lock().unwrap().push((line, action, body));
        (StatusCode::from_u16(status).unwrap(), text)
    }
    let asked = Asked::default();
    let router = Router::new()
        .fallback(handle)
        .with_state((asked.clone(), answer));
    (serve(router), asked)
}

fn lines(asked: &Asked) -> Vec<String> {
    let asked = asked.lock().unwrap();
    asked.iter().map(|(line, _, _)| line.clone()).collect()
}

/// A receiver is told this Mac's network address; the test's proxy listens on loopback only.
fn local(url: &str) -> String {
    let mut url = reqwest::Url::parse(url).unwrap();
    url.set_host(Some("127.0.0.1")).unwrap();
    url.to_string()
}

fn film() -> Vec<u8> {
    std::fs::read(concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../Harbor/Tests/HarborPlayerTests/Fixtures/Test.Show.S01E02.mkv"
    ))
    .unwrap()
}

/// A playlist goes to a receiver as it is, so these tests need no ffmpeg.
fn playlist_host() -> String {
    let host = serve(Router::new().route(
        "/show/main.m3u8",
        axum::routing::get(|| async { "#EXTM3U\n#EXTINF:2,\none.ts\n" }),
    ));
    format!("{host}/show/main.m3u8")
}

fn status() -> Value {
    call("cast_status", json!({})).unwrap()
}

/// One test: the app casts to one receiver at a time, and so does the engine.
#[test]
fn casts_to_each_kind_of_receiver() {
    engine();
    assert_eq!(status(), Value::Null);
    call("cast_stop", json!({})).unwrap();
    chromecast();
    dlna();
    roku();
    airplay();
    cast_server();
    if call("cast_ffmpeg_present", json!({})).unwrap() == true {
        from_disk();
        transcoded();
    } else {
        eprintln!("skipped: no ffmpeg");
    }
    assert_eq!(status(), Value::Null);
}

fn chromecast() {
    let device = chromecast::start();
    let asked = |kind: &str| {
        let asked = device.asked.lock().unwrap();
        asked
            .iter()
            .rev()
            .find(|request| request["type"] == kind)
            .cloned()
            .unwrap_or_else(|| panic!("no {kind}"))
    };
    call(
        "cast_load",
        json!({ "kind": "chromecast", "host": "127.0.0.1", "port": device.port,
                "url": playlist_host(), "title": "A fixture",
                "poster": "https://harbor.example/poster.jpg" }),
    )
    .unwrap();
    assert_eq!(asked("LAUNCH")["appId"], "120F754D");
    let media = asked("LOAD")["media"].clone();
    assert_eq!(media["contentType"], "application/x-mpegURL");
    assert_eq!(media["metadata"]["title"], "A fixture");
    let served = get(&local(media["contentId"].as_str().unwrap()), None);
    assert!(served.body.starts_with(b"#EXTM3U"));

    call("cast_pause", json!({})).unwrap();
    assert_eq!(status()["player_state"], "PAUSED");
    call("cast_play", json!({})).unwrap();
    call("cast_seek", json!({ "sec": 90 })).unwrap();
    let now = status();
    assert_eq!(now["player_state"], "PLAYING");
    assert_eq!(now["position_sec"], 90.0);
    assert_eq!(now["connected"], true);
    call("cast_stop", json!({})).unwrap();
    assert_eq!(asked("STOP")["sessionId"], "session-1");
}

fn dlna() {
    let (origin, asked) = device(|_, action| {
        let body = match action {
            "GetPositionInfo" => "<RelTime>0:01:30</RelTime>",
            "GetTransportInfo" => "<CurrentTransportState>PLAYING</CurrentTransportState>",
            _ => "",
        };
        (200, format!("<Envelope>{body}</Envelope>"))
    });
    call(
        "cast_load",
        json!({ "kind": "dlna", "host": "127.0.0.1", "port": 1, "url": playlist_host(),
                "controlUrl": format!("{origin}/control"), "title": "A <fixture>" }),
    )
    .unwrap();
    let now = status();
    assert_eq!(now["position_sec"], 90.0);
    assert_eq!(now["player_state"], "PLAYING");
    call("cast_seek", json!({ "sec": 3661 })).unwrap();
    call("cast_pause", json!({})).unwrap();
    call("cast_stop", json!({})).unwrap();
    let asked = asked.lock().unwrap();
    let actions: Vec<_> = asked.iter().map(|(_, action, _)| action.as_str()).collect();
    assert_eq!(
        actions,
        [
            "SetAVTransportURI",
            "Play",
            "GetPositionInfo",
            "GetTransportInfo",
            "Seek",
            "Pause",
            "Stop"
        ]
    );
    assert!(asked[0].2.contains("/main.m3u8") && !asked[0].2.contains("A <fixture>"));
    assert!(asked[4].2.contains("01:01:01"));
}

fn roku() {
    let (origin, _) = device(|line, _| match line {
        "GET /query/apps" => (200, r#"<apps><app id="12">Other</app></apps>"#.into()),
        _ => (404, String::new()),
    });
    let load = |origin: &str| {
        call(
            "cast_load",
            json!({ "kind": "roku", "host": "127.0.0.1", "port": 1, "url": playlist_host(),
                    "controlUrl": format!("{origin}/"), "title": "A fixture", "startTimeSec": 30 }),
        )
    };
    let error = load(&origin).unwrap_err();
    assert!(
        error.starts_with("ROKU_MEDIA_ASSISTANT_MISSING: "),
        "{error}"
    );
    assert_eq!(status(), Value::Null);

    let (origin, asked) = device(|line, _| {
        (
            200,
            match line {
                "GET /query/apps" => {
                    r#"<apps><app id="782875" version="1">Media Assistant</app></apps>"#
                }
                "GET /query/media-player" => {
                    r#"<player error="false" state="play"><position>31000 ms</position></player>"#
                }
                _ => "",
            }
            .into(),
        )
    });
    load(&origin).unwrap();
    let now = status();
    assert_eq!(now["position_sec"], 31.0);
    assert_eq!(now["player_state"], "PLAYING");
    call("cast_stop", json!({})).unwrap();
    let lines = lines(&asked);
    let launch = lines.iter().find(|line| line.contains("/launch/")).unwrap();
    assert!(launch.starts_with("POST /launch/782875?"));
    assert!(launch.contains("startMS=30000") && launch.contains("main.m3u8"));
    assert!(lines.last().unwrap().contains("/keypress/"));
}

fn airplay() {
    let (origin, asked) = device(|line, _| {
        let info = "<dict><key>position</key><real>12.5</real><key>rate</key><real>0</real></dict>";
        let playing = line == "GET /playback-info";
        (200, if playing { info.into() } else { String::new() })
    });
    let port: u16 = origin.rsplit(':').next().unwrap().parse().unwrap();
    call(
        "cast_load",
        json!({ "kind": "airplay", "host": "127.0.0.1", "port": port, "url": playlist_host() }),
    )
    .unwrap();
    call("cast_pause", json!({})).unwrap();
    call("cast_seek", json!({ "sec": 12.5 })).unwrap();
    let now = status();
    assert_eq!(now["position_sec"], 12.5);
    assert_eq!(now["player_state"], "PAUSED");
    call("cast_stop", json!({})).unwrap();
    let lines = lines(&asked);
    assert_eq!(lines[0], "POST /play");
    assert!(lines.contains(&"POST /rate?value=0".to_string()));
    assert!(lines.contains(&"POST /scrub?position=12.500000".to_string()));
    assert_eq!(lines.last().unwrap(), "POST /stop");
    assert!(asked.lock().unwrap()[0]
        .2
        .contains("Content-Location: http://"));
}

fn cast_server() {
    until("the torrent engine", 10, || {
        let status = call("torrent_engine_status", json!({})).unwrap();
        (status["ready"] == true).then_some(())
    });
    assert_eq!(
        call("cast_server_status", json!({})).unwrap()["running"],
        false
    );
    call("cast_server_restart", json!({})).unwrap();
    let running = call("cast_server_status", json!({})).unwrap();
    assert_eq!(running["running"], true);
    let port = running["port"].as_u64().unwrap();
    assert!(std::net::TcpStream::connect(("127.0.0.1", port as u16)).is_ok());
    call("cast_server_stop", json!({})).unwrap();
    assert_eq!(
        call("cast_server_status", json!({})).unwrap()["running"],
        false
    );
}

/// A film on this Mac, begun partway. The converted stream starts there, so its zero is that place;
/// a place before it needs a conversion of its own.
fn from_disk() {
    let (origin, asked) = device(|_, action| {
        let body = match action {
            "GetPositionInfo" => "<RelTime>0:00:01</RelTime>",
            "GetTransportInfo" => "<CurrentTransportState>PAUSED_PLAYBACK</CurrentTransportState>",
            _ => "",
        };
        (200, format!("<Envelope>{body}</Envelope>"))
    });
    let film = concat!(
        env!("CARGO_MANIFEST_DIR"),
        "/../Harbor/Tests/HarborPlayerTests/Fixtures/Test.Show.S01E02.mkv"
    );
    call(
        "cast_load",
        json!({ "kind": "dlna", "host": "127.0.0.1", "port": 1, "url": film,
                "controlUrl": format!("{origin}/control"), "startTimeSec": 10 }),
    )
    .unwrap();
    let sent = |n: usize| {
        let asked = asked.lock().unwrap();
        let (_, _, body) = asked
            .iter()
            .filter(|(_, action, _)| action == "SetAVTransportURI")
            .nth(n)
            .unwrap();
        let url = body.split("<CurrentURI>").nth(1).unwrap();
        local(url.split("</CurrentURI>").next().unwrap())
    };
    let first = sent(0);
    until("a segment", 40, || {
        let list = get(&first.replace("master.m3u8", "variant.m3u8"), None);
        String::from_utf8(list.body)
            .unwrap()
            .contains("#EXTINF")
            .then_some(())
    });
    assert_eq!(status()["position_sec"], 11.0);

    call("cast_seek", json!({ "sec": 3 })).unwrap();
    assert_ne!(sent(1), first);
    assert_eq!(get(&first, None).status, 404, "the old conversion is over");
    assert_eq!(status()["position_sec"], 4.0);
    call("cast_stop", json!({})).unwrap();
    let asked = asked.lock().unwrap();
    let orders: Vec<_> = asked
        .iter()
        .map(|(_, action, _)| action.as_str())
        .filter(|action| !action.starts_with("Get"))
        .collect();
    // It was paused, so it rests at the new place too. No order to seek: each stream begins there.
    assert_eq!(
        orders,
        [
            "SetAVTransportURI",
            "Play",
            "SetAVTransportURI",
            "Play",
            "Pause",
            "Stop"
        ]
    );
}

/// A file no receiver takes as it is: segments made by ffmpeg, with subtitles in the picture.
fn transcoded() {
    let film = film();
    let subtitle = "1\n00:00:00,000 --> 00:05:00,000\nA fixture line\n";
    let host = serve(
        Router::new()
            .route(
                "/film.mkv",
                axum::routing::get(
                    move |headers: HeaderMap| async move { ranged(&film, &headers) },
                ),
            )
            .route(
                "/line.srt",
                axum::routing::get(move || async move { subtitle }),
            ),
    );
    let (origin, asked) = device(|_, _| (200, "<Envelope></Envelope>".into()));
    let load = |subtitle: Value| {
        asked.lock().unwrap().clear();
        call(
            "cast_load",
            json!({ "kind": "dlna", "host": "127.0.0.1", "port": 1,
                    "url": format!("{host}/film.mkv"),
                    "controlUrl": format!("{origin}/control"), "subtitle": subtitle,
                    "subStyle": { "font_size": 28 } }),
        )
        .unwrap();
        let sent = asked.lock().unwrap()[0].2.clone();
        let url = sent.split("<CurrentURI>").nth(1).unwrap();
        local(url.split("</CurrentURI>").next().unwrap())
    };
    let segment = |master: &str| {
        let index = String::from_utf8(get(master, None).body).unwrap();
        assert!(index.contains("variant.m3u8"));
        let variant = master.replace("master.m3u8", "variant.m3u8");
        until("a segment", 40, || {
            let list = String::from_utf8(get(&variant, None).body).unwrap();
            let name = list.lines().rfind(|line| line.ends_with(".ts"))?;
            let fetched = get(&master.replace("master.m3u8", name), None);
            (fetched.status == 200 && fetched.body.first() == Some(&0x47)).then_some(fetched.body)
        })
    };
    let plain = load(json!({ "kind": "external", "off": true }));
    assert!(plain.contains("/cast/hls/"));
    let without = segment(&plain);
    call("cast_stop", json!({})).unwrap();
    assert_eq!(get(&plain, None).status, 404, "its files go with it");

    // Drawing text needs an ffmpeg built with libass, which Homebrew's is not.
    let filters = std::process::Command::new("ffmpeg")
        .args(["-hide_banner", "-filters"])
        .output()
        .unwrap();
    if !String::from_utf8_lossy(&filters.stdout).contains(" subtitles ") {
        eprintln!("skipped: ffmpeg cannot draw subtitles");
        return;
    }
    let burned = load(json!({ "kind": "external", "url": format!("{host}/line.srt") }));
    let with = segment(&burned);
    assert_ne!(without, with);
    call("cast_stop", json!({})).unwrap();
}
