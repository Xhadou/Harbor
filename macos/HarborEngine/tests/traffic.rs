mod support;

use serde_json::{json, Value};
use support::*;

/// What a torrent took and gave is counted for as long as the program runs, though pausing,
/// removing and restarting each drop librqbit's own numbers.
#[test]
fn counts_what_a_torrent_received_and_sent() {
    engine();
    let source = home().join("seed");
    std::fs::create_dir_all(&source).unwrap();
    let swarm = runtime().block_on(seed::start(&source));
    let hash = swarm.info_hash.clone();
    let status = |method: &str| call(method, json!({ "infoHash": hash })).unwrap();
    let traffic = || call("torrent_engine_traffic", json!({})).unwrap();
    let count = |traffic: &Value, key: &str| traffic[0][key].as_u64().unwrap();

    assert_eq!(traffic(), json!([]));

    let added = call(
        "torrent_engine_add",
        json!({ "magnet": swarm.magnet(), "trackers": [swarm.tracker], "fileIdx": null }),
    )
    .unwrap();
    let files = added["files"].as_array().unwrap();
    let first = files
        .iter()
        .find(|file| file["path"] == "Season 01/Episode 01.mkv")
        .unwrap()["idx"]
        .as_u64()
        .unwrap() as usize;
    let length = swarm.files[0].bytes.len() as u64;
    call(
        "torrent_engine_select_set",
        json!({ "infoHash": hash, "fileIdxs": [first] }),
    )
    .unwrap();
    until("the episode", 20, || {
        let stats = call(
            "torrent_engine_stats",
            json!({ "infoHash": hash, "fileIdx": first }),
        )
        .unwrap();
        (stats["finished"] == true).then_some(())
    });
    let received = traffic();
    assert_eq!(received.as_array().unwrap().len(), 1);
    assert_eq!(received[0]["infoHash"], hash);
    assert!(count(&received, "received") >= length);
    // Once, not twice: no more than the pieces that hold the file, asked for again at worst.
    assert!(count(&received, "received") < 2 * length);

    status("torrent_engine_pause");
    assert!(count(&traffic(), "received") >= count(&received, "received"));
    runtime().block_on(swarm.stop());

    // The other way round: a second session that has nothing takes the file from the engine.
    let other = home().join("leech");
    std::fs::create_dir_all(&other).unwrap();
    // Choosing the second episode too resumes the torrent, which asks the tracker again. It now
    // wants something, so it stays connected to whoever it finds.
    let second = files
        .iter()
        .find(|file| file["path"] == "Season 01/Episode 02.mkv")
        .unwrap()["idx"]
        .as_u64()
        .unwrap() as usize;
    let want = json!({ "infoHash": hash, "fileIdxs": [first, second] });
    runtime().block_on(swarm.leech(&other, first, || {
        std::thread::scope(|scope| {
            scope
                .spawn(|| call("torrent_engine_select_set", want))
                .join()
                .unwrap()
                .unwrap();
        });
    }));
    until("what was sent", 10, || {
        (count(&traffic(), "sent") >= length).then_some(())
    });
    let both = traffic();
    let kept = |when: &str| {
        let now = traffic();
        assert_eq!(now.as_array().unwrap().len(), 1, "{when}");
        assert_eq!(now[0]["infoHash"], hash, "{when}");
        for key in ["received", "sent"] {
            assert!(count(&now, key) >= count(&both, key), "{key} {when}");
        }
    };

    status("torrent_engine_pause");
    kept("after pausing");
    call(
        "torrent_engine_remove",
        json!({ "infoHash": hash, "deleteFiles": true }),
    )
    .unwrap();
    kept("after removing");
    call("torrent_engine_restart", json!({})).unwrap();
    kept("after a restart");
    call("torrent_engine_set_enabled", json!({ "enabled": false })).unwrap();
    kept("with torrents off");
}
