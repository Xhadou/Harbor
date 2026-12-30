use super::*;
use std::time::{Duration, Instant};

/// One book for the whole program: tests that empty it take turns.
pub(crate) static TURN: Mutex<()> = Mutex::new(());

/// A server on this machine that gives `answer` once and hangs up. Its address counts as if it
/// were outside.
pub(crate) fn answers(answer: Vec<u8>) -> String {
    use std::io::{Read, Write};
    let server = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
    let port = server.local_addr().unwrap().port();
    std::thread::spawn(move || {
        let (mut caller, _) = server.accept().unwrap();
        let _ = caller.read(&mut [0; 4096]);
        let _ = caller.write_all(&answer);
    });
    format!("http://127.0.0.1:{port}/counted/film")
}

pub(crate) fn received(kind: Kind, of: Option<&str>) -> u64 {
    take()
        .iter()
        .filter(|u| u.kind == kind && u.of.as_deref() == of)
        .map(|u| u.received)
        .sum()
}

#[test]
fn this_device_and_the_home_network_dont_count() {
    // The same list as tests/usage-meter.test.ts.
    for url in [
        "http://127.0.0.1:11470/a",
        "http://localhost:1420/x",
        "http://ipc.localhost/a",
        "http://[::1]:80/",
        "http://10.1.2.3/film.mkv",
        "http://172.16.0.1/",
        "http://172.31.255.255/",
        "http://192.168.1.10:8096/",
        "http://169.254.1.1/",
        "http://[fd00::1]/",
        "http://[fe80::1]/",
        "http://[::ffff:192.168.1.1]/",
        "http://nas.local/film.mkv",
        "file:///C:/Films/a.mkv",
        "/Users/a/film.mkv",
        "C:\\Films\\a.mkv",
        "",
    ] {
        assert!(!counts(url), "{url}");
    }
    for url in [
        "https://example.com/film.mkv",
        "http://172.32.0.1/",
        "http://8.8.8.8/",
        "http://[2606:4700::1]/",
        "rtmp://live.example.com/a",
        "https://local.example.com/",
    ] {
        assert!(counts(url), "{url}");
    }
}

#[test]
fn taking_empties_the_sums_and_a_download_keeps_its_name() {
    let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
    take();
    let film = meter(Kind::Film, "https://a.example/film");
    film.got(1000);
    film.got(24);
    let saved = meter_of(Kind::Download, Some("d1"), "https://a.example/file");
    saved.got(7);
    saved.gave(3);
    meter(Kind::Film, "http://127.0.0.1:9/film").got(5000);
    let mut used = take();
    used.sort_by_key(|u| u.received);
    assert_eq!(
        used,
        [
            Use {
                kind: Kind::Download,
                of: Some("d1".into()),
                received: 7,
                sent: 3
            },
            Use {
                kind: Kind::Film,
                of: None,
                received: 1024,
                sent: 0
            },
        ]
    );
    assert!(take().is_empty());
    // A film that is still being read goes on counting after the sums were taken.
    film.got(6);
    assert_eq!(take()[0].received, 6);
}

#[test]
fn speed_becomes_bytes() {
    let _turn = TURN.lock().unwrap_or_else(|e| e.into_inner());
    take();
    let mut reading = Reading::default();
    let start = Instant::now();
    let film = |speed| move || Some(("https://a.example/film".to_string(), speed));
    reading.tick_at(start, film(9_999));
    reading.tick_at(start + Duration::from_millis(400), || {
        panic!("asked too often")
    });
    reading.tick_at(start + Duration::from_secs(2), film(1_000));
    reading.tick_at(start + Duration::from_secs(3), || None);
    reading.tick_at(start + Duration::from_secs(4), film(500));
    // The computer slept.
    reading.tick_at(start + Duration::from_secs(4000), film(500));
    assert_eq!(take().iter().map(|u| u.received).sum::<u64>(), 2_500);
}
