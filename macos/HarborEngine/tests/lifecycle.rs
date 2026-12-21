mod support;

use serde_json::json;
use std::ffi::CString;
use support::*;

/// The whole life of an engine, in one test: the process has only one.
#[test]
fn starts_answers_stops_and_starts_again() {
    // Not running: nothing is promised.
    let method = CString::new("torrent_engine_status").unwrap();
    assert!(!unsafe { harbor_engine::harbor_engine_call(1, method.as_ptr(), c"{}".as_ptr()) });
    assert!(!stop());

    assert!(start(&json!({ "dataDir": "/x" }))
        .unwrap_err()
        .contains("cacheDir"));
    let missing = unsafe {
        let error = harbor_engine::harbor_engine_start(
            std::ptr::null(),
            ignore_reply,
            ignore_event,
            std::ptr::null_mut(),
        );
        let text = std::ffi::CStr::from_ptr(error)
            .to_str()
            .unwrap()
            .to_string();
        harbor_engine::harbor_engine_free_string(error);
        text
    };
    assert!(missing.contains("missing"));

    for _ in 0..2 {
        start(&config()).unwrap();
        assert!(start(&config()).unwrap_err().contains("already running"));
        assert!(call("nothing_like_this", json!({})).is_err());
        assert!(call("cast_seek", json!({ "sec": "soon" }))
            .unwrap_err()
            .contains("invalid arguments"));
        // A null method is refused, not read.
        assert!(!unsafe { harbor_engine::harbor_engine_call(2, std::ptr::null(), c"{}".as_ptr()) });

        let proxied = call(
            "proxy_register",
            json!({ "args": { "url": "http://127.0.0.1:9/a.mp4" } }),
        )
        .unwrap()["url"]
            .as_str()
            .unwrap()
            .to_string();
        let address = proxied.split('/').nth(2).unwrap().to_string();
        assert!(address.starts_with("127.0.0.1:"));
        assert!(std::net::TcpStream::connect(&address).is_ok());
        until("the torrent engine", 10, || {
            let status = call("torrent_engine_status", json!({})).unwrap();
            (status["ready"] == true).then_some(())
        });

        // A call left waiting is answered by the stop.
        let host = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let waiting = begin(
            "download_start",
            json!({ "id": "a", "url": format!("http://{}/a.mp4", host.local_addr().unwrap()),
                    "dest": home().join("downloads/a.mp4") }),
        );
        let asked = std::time::Instant::now();
        assert!(stop());
        assert!(asked.elapsed().as_secs() < 8);
        assert_eq!(waiting.recv().unwrap(), Err("engine stopped".to_string()));
        assert!(std::net::TcpStream::connect(&address).is_err());
        assert!(!stop());
    }
}

unsafe extern "C" fn ignore_reply(
    _: *mut std::ffi::c_void,
    _: u64,
    _: bool,
    _: *const std::ffi::c_char,
) {
}
unsafe extern "C" fn ignore_event(
    _: *mut std::ffi::c_void,
    _: *const std::ffi::c_char,
    _: *const std::ffi::c_char,
) {
}
