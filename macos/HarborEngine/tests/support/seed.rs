//! A torrent made here and seeded by a librqbit session of its own, with a tracker on loopback
//! that knows only that session and the ones that join it. No public tracker, no DHT, no port
//! mapping.

use std::path::Path;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use librqbit::{AddTorrent, AddTorrentOptions, CreateTorrentOptions, Session, SessionOptions};

pub struct SeededFile {
    pub path: &'static str,
    pub bytes: Vec<u8>,
}

pub struct Swarm {
    pub info_hash: String,
    pub tracker: String,
    pub files: Vec<SeededFile>,
    session: Arc<Session>,
    torrent: Vec<u8>,
    /// Whom the tracker names.
    peers: Arc<Mutex<Vec<u16>>>,
}

impl Swarm {
    pub fn magnet(&self) -> String {
        format!("magnet:?xt=urn:btih:{}", self.info_hash)
    }

    pub async fn stop(&self) {
        self.session.stop().await;
    }

    /// A second session that knows nobody: it gets the chosen file from whoever the tracker
    /// sends to it, and returns once it has all of it. The tracker names it from the moment
    /// `ask` is called, which makes somebody ask the tracker.
    pub async fn leech(&self, dir: &Path, file: usize, ask: impl FnOnce()) {
        let session = session(dir).await;
        let handle = session
            .add_torrent(
                AddTorrent::from_bytes(self.torrent.clone()),
                Some(AddTorrentOptions {
                    only_files: Some(vec![file]),
                    ..Default::default()
                }),
            )
            .await
            .unwrap()
            .into_handle()
            .unwrap();
        *self.peers.lock().unwrap() = vec![session.tcp_listen_port().unwrap()];
        ask();
        tokio::time::timeout(Duration::from_secs(30), handle.wait_until_completed())
            .await
            .expect("the second session gets the file")
            .unwrap();
        session.stop().await;
    }
}

async fn session(dir: &Path) -> Arc<Session> {
    Session::new_with_opts(
        dir.to_path_buf(),
        SessionOptions {
            disable_dht: true,
            disable_dht_persistence: true,
            persistence: None,
            listen_port_range: Some(26881..26981),
            enable_upnp_port_forwarding: false,
            ..Default::default()
        },
    )
    .await
    .unwrap()
}

/// Bytes nothing can compress or guess, the same on every run.
pub fn noise(mut seed: u64, length: usize) -> Vec<u8> {
    let mut bytes = Vec::with_capacity(length + 8);
    while bytes.len() < length {
        seed ^= seed << 13;
        seed ^= seed >> 7;
        seed ^= seed << 17;
        bytes.extend_from_slice(&seed.to_le_bytes());
    }
    bytes.truncate(length);
    bytes
}

pub async fn start(dir: &Path) -> Swarm {
    let files = vec![
        SeededFile {
            path: "Season 01/Episode 01.mkv",
            bytes: noise(11, 1_500_000),
        },
        SeededFile {
            path: "Season 01/Episode 02.mkv",
            bytes: noise(12, 2_500_000),
        },
        SeededFile {
            path: "notes.txt",
            bytes: noise(13, 700),
        },
    ];
    let root = dir.join("Harbour Lights");
    for file in &files {
        let path = root.join(file.path);
        std::fs::create_dir_all(path.parent().unwrap()).unwrap();
        std::fs::write(path, &file.bytes).unwrap();
    }
    let torrent = librqbit::create_torrent(
        &root,
        CreateTorrentOptions {
            name: Some("Harbour Lights"),
            piece_length: Some(65_536),
        },
    )
    .await
    .unwrap();
    let info_hash = format!("{:?}", torrent.info_hash());

    let session = session(dir).await;
    let handle = session
        .add_torrent(
            AddTorrent::from_bytes(torrent.as_bytes().unwrap()),
            Some(AddTorrentOptions {
                output_folder: Some(root.to_string_lossy().into_owned()),
                overwrite: true,
                ..Default::default()
            }),
        )
        .await
        .unwrap()
        .into_handle()
        .unwrap();
    tokio::time::timeout(Duration::from_secs(20), handle.wait_until_completed())
        .await
        .expect("the seeding session checks its own files")
        .unwrap();

    let peers = Arc::new(Mutex::new(vec![session.tcp_listen_port().unwrap()]));
    let named = peers.clone();
    let router = axum::Router::new().route(
        "/announce",
        axum::routing::get(move || {
            let ports = named.lock().unwrap().clone();
            let mut answer = format!(
                "d8:completei1e10:incompletei0e8:intervali60e5:peers{}:",
                ports.len() * 6
            )
            .into_bytes();
            for port in ports {
                answer.extend_from_slice(&[127, 0, 0, 1]);
                answer.extend_from_slice(&port.to_be_bytes());
            }
            answer.push(b'e');
            async move { answer }
        }),
    );
    let listener = tokio::net::TcpListener::bind("127.0.0.1:0").await.unwrap();
    let tracker = format!("http://{}/announce", listener.local_addr().unwrap());
    tokio::spawn(async move { axum::serve(listener, router).await.unwrap() });
    Swarm {
        info_hash,
        tracker,
        files,
        session,
        torrent: torrent.as_bytes().unwrap().to_vec(),
        peers,
    }
}
