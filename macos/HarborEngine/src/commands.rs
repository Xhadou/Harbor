//! What Swift may call. The names and arguments are those of the Tauri commands (camelCase JSON),
//! so the two apps can be compared call by call.

use std::collections::HashMap;

use serde::Serialize;
use serde_json::Value;

use crate::cast::*;
use crate::cast_subs::{CastSub, CastSubStyle};
use crate::discord_rp::*;
use crate::download::*;
use crate::download_files::*;
use crate::host::{AppHandle, Channel, Manager};
use crate::stream_proxy::*;
use crate::thumbs::*;
use crate::torrent_engine::*;
use crate::trailer::*;
use crate::transcode::TranscodeProfile;

fn ok(value: impl Serialize) -> Result<Value, String> {
    serde_json::to_value(value).map_err(|error| error.to_string())
}

/// Reads the arguments a command names out of the call's JSON object.
macro_rules! take {
    ($args:expr => $($name:ident: $kind:ty),* $(,)?) => {
        #[derive(serde::Deserialize)]
        #[serde(rename_all = "camelCase")]
        struct Args { $($name: $kind),* }
        let Args { $($name),* } =
            serde_json::from_str($args).map_err(|error| format!("invalid arguments: {error}"))?;
    };
}

mod subsync;

/// Files are looked at on tokio's blocking threads.
async fn blocking<T: Send + 'static>(
    work: impl FnOnce() -> T + Send + 'static,
) -> Result<T, String> {
    tokio::task::spawn_blocking(work)
        .await
        .map_err(|_| "internal error".to_string())
}

pub async fn run(app: &AppHandle, method: &str, args: &str) -> Result<Value, String> {
    match method {
        "resolve_youtube_stream" | "fetch_trailer" => Box::pin(trailers(app, method, args)).await,
        "resolve_playback_redirect" => Box::pin(streams(app, method, args)).await,
        "harbor_download_dir" => ok(harbor_download_dir(app.clone())?),
        "torrent_sync_availability"
        | "torrent_sync_subtitle"
        | "torrent_score_transform"
        | "sync_subtitle"
        | "subtitle_extract"
        | "vad_speech_window"
        | "audio_probe_tracks"
        | "compute_moviehash" => Box::pin(subsync::run(app, method, args)).await,
        _ if method.starts_with("subsync_") || method.starts_with("moonshine_") => {
            Box::pin(subsync::run(app, method, args)).await
        }
        _ if method.starts_with("torrent_") => Box::pin(torrents(app, method, args)).await,
        _ if method.starts_with("proxy_") => Box::pin(streams(app, method, args)).await,
        _ if method.starts_with("download_") => Box::pin(downloads(app, method, args)).await,
        _ if method.starts_with("cast_") => Box::pin(casting(app, method, args)).await,
        "lan_ip" => ok(blocking(crate::dlna::lan_ip).await?),
        _ if method.starts_with("thumbs_") => Box::pin(thumbnails(app, method, args)).await,
        _ if method.starts_with("discord_") => presence(app, method, args),
        #[cfg(test)]
        "panic" => panic!("a helper failed"),
        _ => unknown(method),
    }
}

fn unknown(method: &str) -> Result<Value, String> {
    Err(format!("unknown method: {method}"))
}

/// librqbit refuses to pause what is paused and to resume what runs. The Tauri app drops that
/// error in its frontend; for a Swift caller it is simply done.
fn settled(result: Result<(), String>) -> Result<(), String> {
    match result {
        Err(error) if error.contains("already live") || error.contains("already paused") => Ok(()),
        result => result,
    }
}

async fn torrents(app: &AppHandle, method: &str, args: &str) -> Result<Value, String> {
    let app = app.clone();
    match method {
        "torrent_engine_status" => ok(torrent_engine_status()),
        "torrent_engine_set_enabled" => {
            take!(args => enabled: bool);
            ok(torrent_engine_set_enabled(enabled).await?)
        }
        "torrent_engine_add" => {
            take!(args => magnet: String, trackers: Vec<String>, file_idx: Option<usize>);
            ok(torrent_engine_add(app, magnet, trackers, file_idx).await?)
        }
        "torrent_engine_select" => {
            take!(args => info_hash: String, file_idx: usize);
            ok(torrent_engine_select(info_hash, file_idx).await?)
        }
        "torrent_engine_select_set" => {
            take!(args => info_hash: String, file_idxs: Vec<usize>);
            ok(settled(
                torrent_engine_select_set(info_hash, file_idxs).await,
            )?)
        }
        "torrent_engine_stats" => {
            take!(args => info_hash: String, file_idx: Option<usize>);
            ok(torrent_engine_stats(info_hash, file_idx).await?)
        }
        "torrent_engine_list" => ok(torrent_engine_list()),
        "torrent_engine_traffic" => ok(torrent_engine_traffic()),
        "torrent_engine_pause" => {
            take!(args => info_hash: String);
            ok(settled(torrent_engine_pause(info_hash).await)?)
        }
        "torrent_engine_resume" => {
            take!(args => info_hash: String);
            ok(settled(torrent_engine_resume(info_hash).await)?)
        }
        "torrent_engine_remove" => {
            take!(args => info_hash: String, delete_files: bool);
            ok(torrent_engine_remove(info_hash, delete_files).await?)
        }
        "torrent_engine_set_options" => {
            take!(args => dir: Option<String>, retention_hours: u64, max_gb: u64, restart: bool);
            ok(torrent_engine_set_options(app, dir, retention_hours, max_gb, restart).await?)
        }
        "torrent_engine_restart" => ok(torrent_engine_restart(app).await?),
        "torrent_engine_hard_reset" => ok(torrent_engine_hard_reset(app).await?),
        "torrent_engine_selftest" => ok(torrent_engine_selftest(app).await),
        _ => unknown(method),
    }
}

async fn streams(app: &AppHandle, method: &str, args: &str) -> Result<Value, String> {
    match method {
        "proxy_register" => {
            take!(args => args: RegisterArgs);
            ok(proxy_register(args, app.state()).await?)
        }
        "proxy_unregister" => {
            take!(args => session_id: String);
            ok(proxy_unregister(session_id, app.state()).await?)
        }
        "proxy_gc_idle" => ok(proxy_gc_idle(app.state()).await?),
        "resolve_playback_redirect" => {
            take!(args => url: String);
            ok(crate::playback_redirect::resolve_playback_redirect(url).await)
        }
        _ => unknown(method),
    }
}

async fn downloads(app: &AppHandle, method: &str, args: &str) -> Result<Value, String> {
    match method {
        "download_start" => {
            take!(args => id: String, url: String, dest: String,
                headers: Option<HashMap<String, String>>, media_kind: Option<String>);
            let events = Channel::new(app.clone(), "download", id.clone());
            ok(download_start(app.state(), id, url, dest, headers, events, media_kind).await?)
        }
        "download_cancel" => {
            take!(args => id: String);
            ok(download_cancel(app.state(), id))
        }
        "download_file_info" => {
            take!(args => path: String);
            ok(blocking(move || download_file_info(path)).await??)
        }
        "download_delete_file" => {
            take!(args => path: String, expected_canonical_path: Option<String>,
                protected_paths: Option<Vec<String>>);
            ok(
                download_delete_file(app.clone(), path, expected_canonical_path, protected_paths)
                    .await?,
            )
        }
        _ => unknown(method),
    }
}

async fn casting(app: &AppHandle, method: &str, args: &str) -> Result<Value, String> {
    match method {
        "cast_discover" => ok(cast_discover().await?),
        "cast_load" => {
            take!(args => host: String, port: u16, url: String, title: Option<String>,
                poster: Option<String>, content_type: Option<String>, start_time_sec: Option<f64>,
                kind: Option<String>, control_url: Option<String>,
                headers: Option<HashMap<String, String>>, transcode: Option<bool>,
                profile: Option<TranscodeProfile>, subtitle: Option<CastSub>,
                sub_style: Option<CastSubStyle>, audio_only: Option<bool>,
                audio_track_ordinal: Option<u32>, audio_start_paused: Option<bool>);
            ok(cast_load(
                app.state(),
                host,
                port,
                url,
                title,
                poster,
                content_type,
                start_time_sec,
                kind,
                control_url,
                headers,
                transcode,
                profile,
                subtitle,
                sub_style,
                audio_only,
                audio_track_ordinal,
                audio_start_paused,
            )
            .await?)
        }
        "cast_play" => ok(cast_play().await?),
        "cast_pause" => ok(cast_pause().await?),
        "cast_seek" => {
            take!(args => sec: f64);
            ok(cast_seek(app.state(), sec).await?)
        }
        "cast_stop" => ok(cast_stop(app.state()).await?),
        "cast_status" => ok(cast_status(app.state()).await?),
        "cast_ffmpeg_present" => ok(blocking(crate::transcode::cast_ffmpeg_present).await?),
        "cast_server_status" => ok(crate::cast_server::cast_server_status()),
        "cast_server_restart" => ok(crate::cast_server::cast_server_restart(app.clone()).await?),
        // Not the command of the same name: that one also ends every process called
        // stremio-server on the Mac, which would be another app's.
        "cast_server_stop" => ok(crate::cast_server::stop()),
        _ => unknown(method),
    }
}

async fn trailers(app: &AppHandle, method: &str, args: &str) -> Result<Value, String> {
    take!(args => video_id: String, quality: Option<String>);
    match method {
        "resolve_youtube_stream" => {
            ok(resolve_youtube_stream(video_id, quality, app.clone()).await?)
        }
        "fetch_trailer" => ok(fetch_trailer(video_id, quality, app.clone()).await?),
        _ => unknown(method),
    }
}

async fn thumbnails(app: &AppHandle, method: &str, args: &str) -> Result<Value, String> {
    match method {
        "thumbs_set_url" => {
            take!(args => url: String, headers: Option<HashMap<String, String>>);
            ok(thumbs_set_url(app.state(), url, headers).await?)
        }
        "thumbs_spawn_eager" => ok(thumbs_spawn_eager(app.state()).await?),
        "thumbs_get" => {
            take!(args => time_sec: f64, session: String);
            ok(thumbs_get(app.clone(), app.state(), time_sec, session).await?)
        }
        "thumbs_prefetch" => {
            take!(args => session: String, times: Vec<f64>, duration_sec: Option<f64>, helpers: Option<usize>);
            ok(thumbs_prefetch(app.clone(), app.state(), session, times, duration_sec, helpers).await?)
        }
        "thumbs_stop" => ok(thumbs_stop(app.state()).await?),
        _ => unknown(method),
    }
}

fn presence(app: &AppHandle, method: &str, args: &str) -> Result<Value, String> {
    match method {
        "discord_set_enabled" => {
            take!(args => on: bool);
            ok(discord_set_enabled(app.state(), on))
        }
        "discord_set_presence" => {
            take!(args => p: PresenceInput);
            ok(discord_set_presence(app.state(), p))
        }
        "discord_clear" => ok(discord_clear(app.state())),
        _ => unknown(method),
    }
}
