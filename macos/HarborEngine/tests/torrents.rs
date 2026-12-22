mod support;

use serde_json::{json, Value};
use support::*;

/// Metadata, bytes and progress all come from the local seeding session, over the real peer
/// protocol; the tracker is on loopback too.
#[test]
fn streams_a_torrent_seeded_on_this_mac() {
    engine();
    let source = home().join("seed");
    std::fs::create_dir_all(&source).unwrap();
    let swarm = runtime().block_on(seed::start(&source));
    let hash = swarm.info_hash.clone();
    let status = |method: &str| call(method, json!({ "infoHash": hash }));
    let stats = |file: usize| {
        call(
            "torrent_engine_stats",
            json!({ "infoHash": hash, "fileIdx": file }),
        )
        .unwrap()
    };

    let added = call(
        "torrent_engine_add",
        json!({ "magnet": swarm.magnet(), "trackers": [swarm.tracker], "fileIdx": null }),
    )
    .unwrap();
    assert_eq!(added["info_hash"], hash);
    assert_eq!(added["already_managed"], false);
    let files = added["files"].as_array().unwrap();
    assert_eq!(files.len(), 3);
    let index = |path: &str| {
        let file = files.iter().find(|file| file["path"] == path).unwrap();
        file["idx"].as_u64().unwrap() as usize
    };
    let (first, second) = (
        index("Season 01/Episode 01.mkv"),
        index("Season 01/Episode 02.mkv"),
    );
    assert_eq!(files[second]["name"], "Episode 02.mkv");
    assert_eq!(files[second]["length"], swarm.files[1].bytes.len());

    // Added paused: nothing is fetched until something plays.
    let listed = call("torrent_engine_list", json!({})).unwrap();
    assert_eq!(listed[0]["infoHash"], hash);
    assert_eq!(listed[0]["paused"], true);
    assert_eq!(stats(second)["downloaded"], 0);

    let base = added["stream_base"].as_str().unwrap();
    assert!(base.starts_with("http://127.0.0.1:"));
    let url = |file: usize| format!("{base}/{hash}/{file}");
    let part = get(&url(second), Some("bytes=1000000-1099999"));
    assert_eq!(part.status, 206);
    assert_eq!(
        part.headers["content-range"],
        "bytes 1000000-1099999/2500000"
    );
    assert_eq!(part.headers["content-type"], "video/x-matroska");
    assert!(part.body == swarm.files[1].bytes[1_000_000..1_100_000]);

    call(
        "torrent_engine_select",
        json!({ "infoHash": hash, "fileIdx": first }),
    )
    .unwrap();
    assert!(get(&url(first), None).body == swarm.files[0].bytes);
    until("the first episode", 10, || {
        let stats = stats(first);
        (stats["streamProgress"] == stats["streamLen"]).then_some(())
    });
    assert_eq!(stats(first)["streamLen"], swarm.files[0].bytes.len());

    let paused = || call("torrent_engine_list", json!({})).unwrap()[0]["paused"] == true;
    status("torrent_engine_pause").unwrap();
    assert!(paused());
    // Already so, which is no error.
    status("torrent_engine_pause").unwrap();

    // Chosen while paused: librqbit can lose its only peer when files are chosen in the moment
    // it lets go of a peer it has no use for.
    call(
        "torrent_engine_select_set",
        json!({ "infoHash": hash, "fileIdxs": [first, second] }),
    )
    .unwrap();
    assert!(!paused());
    until("both episodes", 20, || {
        (stats(second)["finished"] == true).then_some(())
    });
    status("torrent_engine_resume").unwrap();
    status("torrent_engine_pause").unwrap();
    status("torrent_engine_resume").unwrap();
    assert!(!paused());

    let again = call(
        "torrent_engine_add",
        json!({ "magnet": swarm.magnet(), "trackers": [], "fileIdx": second }),
    )
    .unwrap();
    assert_eq!(again["already_managed"], true);

    let cache = home().join("cache/engine");
    let on_disk = || {
        walk(&cache)
            .iter()
            .any(|path| path.ends_with("Episode 01.mkv"))
    };
    assert!(on_disk());
    call(
        "torrent_engine_remove",
        json!({ "infoHash": hash, "deleteFiles": true }),
    )
    .unwrap();
    assert!(!on_disk());
    assert_eq!(call("torrent_engine_list", json!({})).unwrap(), json!([]));
    assert_eq!(get(&url(first), None).status, 404);

    // Options are kept, and a restart moves the cache.
    let elsewhere = home().join("elsewhere");
    let moved = call(
        "torrent_engine_set_options",
        json!({ "dir": elsewhere, "retentionHours": 48, "maxGb": 20, "restart": true }),
    )
    .unwrap();
    assert_eq!(moved["ready"], true);
    assert!(elsewhere.join("harbor-stream-cache").is_dir());
    let kept: Value =
        serde_json::from_slice(&std::fs::read(home().join("cache/engine.json")).unwrap()).unwrap();
    assert_eq!(kept["retention_hours"], 48);

    let off = call("torrent_engine_set_enabled", json!({ "enabled": false })).unwrap();
    assert_eq!(off["ready"], false);
    assert!(call(
        "torrent_engine_add",
        json!({ "magnet": swarm.magnet(), "trackers": [], "fileIdx": null }),
    )
    .unwrap_err()
    .contains("disabled"));
    runtime().block_on(swarm.stop());
}

fn walk(dir: &std::path::Path) -> Vec<std::path::PathBuf> {
    walkdir::WalkDir::new(dir)
        .into_iter()
        .flatten()
        .map(|entry| entry.into_path())
        .collect()
}
