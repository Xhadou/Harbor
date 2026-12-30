//! The seeding half of the torrent tests, for HarborEngineTests: prints what it seeds as one line
//! of JSON and runs until its standard input closes. `loopback_seed <empty directory>`

// The tests use more of it than this does.
#[allow(dead_code)]
#[path = "../tests/support/seed.rs"]
mod seed;

use sha2::{Digest, Sha256};

#[tokio::main]
async fn main() {
    let dir = std::env::args()
        .nth(1)
        .expect("usage: loopback_seed <directory>");
    let swarm = seed::start(std::path::Path::new(&dir)).await;
    let files: Vec<_> = swarm
        .files
        .iter()
        .map(|file| {
            serde_json::json!({
                "path": file.path,
                "length": file.bytes.len(),
                "sha256": format!("{:x}", Sha256::digest(&file.bytes)),
            })
        })
        .collect();
    println!(
        "{}",
        serde_json::json!({
            "infoHash": swarm.info_hash,
            "magnet": swarm.magnet(),
            "tracker": swarm.tracker,
            "files": files,
        })
    );
    let _ =
        tokio::task::spawn_blocking(|| std::io::copy(&mut std::io::stdin(), &mut std::io::sink()))
            .await;
    swarm.stop().await;
}
