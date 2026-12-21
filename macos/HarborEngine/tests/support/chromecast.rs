//! A Chromecast on loopback: TLS, length-prefixed protobuf, and the three channels Harbor talks
//! to. It keeps the requests it was sent.

use std::io::{Read, Write};
use std::net::TcpListener;
use std::process::Command;
use std::sync::{Arc, Mutex};

use rustls::pki_types::pem::PemObject;
use rustls::pki_types::{CertificateDer, PrivateKeyDer};
use rustls::{ServerConfig, ServerConnection, StreamOwned};
use serde_json::{json, Value};

use super::home;

pub struct Chromecast {
    pub port: u16,
    pub asked: Arc<Mutex<Vec<Value>>>,
}

/// A key for this run only, so none is kept in the repository.
fn identity() -> (CertificateDer<'static>, PrivateKeyDer<'static>) {
    let (key, cert) = (home().join("key.pem"), home().join("cert.pem"));
    // rustls takes version 3 certificates only, and those have an extension.
    let form = home().join("openssl.cnf");
    let text = "[req]\ndistinguished_name=name\nx509_extensions=v3\n[name]\n[v3]\nsubjectAltName=IP:127.0.0.1\n";
    std::fs::write(&form, text).unwrap();
    let made = Command::new("/usr/bin/openssl")
        .args(["req", "-x509", "-newkey", "rsa:2048", "-nodes"])
        .args(["-days", "2", "-subj", "/CN=fixture"])
        .arg("-config")
        .arg(&form)
        .arg("-keyout")
        .arg(&key)
        .arg("-out")
        .arg(&cert)
        .output()
        .unwrap();
    assert!(made.status.success());
    (
        CertificateDer::from_pem_file(cert).unwrap(),
        PrivateKeyDer::from_pem_file(key).unwrap(),
    )
}

pub fn start() -> Chromecast {
    let (cert, key) = identity();
    let provider = Arc::new(rustls::crypto::ring::default_provider());
    let config = ServerConfig::builder_with_provider(provider)
        .with_safe_default_protocol_versions()
        .unwrap()
        .with_no_client_auth()
        .with_single_cert(vec![cert], key)
        .unwrap();
    let config = Arc::new(config);
    let listener = TcpListener::bind("127.0.0.1:0").unwrap();
    let port = listener.local_addr().unwrap().port();
    let asked = Arc::new(Mutex::new(Vec::new()));
    let (seen, player) = (asked.clone(), Arc::new(Mutex::new((0.0, "IDLE"))));
    std::thread::spawn(move || {
        for stream in listener.incoming().flatten() {
            let tls = ServerConnection::new(config.clone()).unwrap();
            let (seen, player) = (seen.clone(), player.clone());
            std::thread::spawn(move || talk(StreamOwned::new(tls, stream), seen, player));
        }
    });
    Chromecast { port, asked }
}

fn talk(
    mut stream: impl Read + Write,
    seen: Arc<Mutex<Vec<Value>>>,
    player: Arc<Mutex<(f64, &'static str)>>,
) {
    loop {
        let mut length = [0u8; 4];
        if stream.read_exact(&mut length).is_err() {
            return;
        }
        let mut message = vec![0u8; u32::from_be_bytes(length) as usize];
        if stream.read_exact(&mut message).is_err() {
            return;
        }
        let [_, source, destination, namespace, _, payload] = fields(&message);
        let request: Value = serde_json::from_str(&payload).unwrap();
        seen.lock().unwrap().push(request.clone());
        if let Some(answer) = answer(&request, &mut player.lock().unwrap()) {
            // From whom it was sent to, back to the sender.
            let message = encode(&destination, &source, &namespace, &answer.to_string());
            let mut out = (message.len() as u32).to_be_bytes().to_vec();
            out.extend(message);
            if stream.write_all(&out).and_then(|_| stream.flush()).is_err() {
                return;
            }
        }
    }
}

fn answer(request: &Value, player: &mut (f64, &'static str)) -> Option<Value> {
    let kind = request["type"].as_str()?;
    match kind {
        "PING" => return Some(json!({ "type": "PONG" })),
        "LAUNCH" | "STOP" => {
            let running = json!([{
                "appId": request["appId"], "sessionId": "session-1", "transportId": "transport-1",
                "displayName": "Fixture", "statusText": "",
                "namespaces": [{ "name": "urn:x-cast:com.google.cast.media" }],
            }]);
            let applications = if kind == "LAUNCH" { running } else { json!([]) };
            return Some(json!({
                "type": "RECEIVER_STATUS", "requestId": request["requestId"],
                "status": { "applications": applications, "volume": { "level": 1.0, "muted": false } },
            }));
        }
        "LOAD" | "PLAY" => player.1 = "PLAYING",
        "PAUSE" => player.1 = "PAUSED",
        "SEEK" => player.0 = request["currentTime"].as_f64()?,
        "GET_STATUS" => {}
        _ => return None,
    }
    Some(json!({
        "type": "MEDIA_STATUS", "requestId": request["requestId"],
        "status": [{ "mediaSessionId": 7, "playbackRate": 1.0, "playerState": player.1,
                     "currentTime": player.0, "supportedMediaCommands": 15 }],
    }))
}

/// The six fields of a CastMessage: version, source, destination, namespace, payload type, text.
fn fields(message: &[u8]) -> [String; 6] {
    let mut out: [String; 6] = Default::default();
    let mut at = 0;
    let varint = |at: &mut usize| {
        let (mut value, mut shift) = (0usize, 0);
        loop {
            let byte = message[*at];
            *at += 1;
            value |= ((byte & 0x7f) as usize) << shift;
            if byte & 0x80 == 0 {
                return value;
            }
            shift += 7;
        }
    };
    while at < message.len() {
        let tag = varint(&mut at);
        let value = varint(&mut at);
        if tag & 7 == 2 {
            out[(tag >> 3) - 1] = String::from_utf8(message[at..at + value].to_vec()).unwrap();
            at += value;
        }
    }
    out
}

fn encode(source: &str, destination: &str, namespace: &str, payload: &str) -> Vec<u8> {
    let mut out = vec![1 << 3, 0];
    let mut text = |field: u8, text: &str| {
        out.push(field << 3 | 2);
        let mut length = text.len();
        while length > 0x7f {
            out.push(length as u8 | 0x80);
            length >>= 7;
        }
        out.push(length as u8);
        out.extend(text.as_bytes());
    };
    text(2, source);
    text(3, destination);
    text(4, namespace);
    text(6, payload);
    out.extend([5 << 3, 0]);
    out
}
