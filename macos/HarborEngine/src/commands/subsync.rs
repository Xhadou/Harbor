//! Subtitle sync (`src-tauri/src/subsync`), as src-tauri registers it.

use std::collections::HashMap;

use serde_json::Value;

use super::{ok, unknown};
use crate::host::AppHandle;
use crate::subsync::analysis_windows::RequestedValidationWindow;
use crate::subsync::scorer::{PreflightCandidateInput, ScoreTransform};
use crate::subsync::*;

type Headers = Option<HashMap<String, String>>;

pub async fn run(app: &AppHandle, method: &str, args: &str) -> Result<Value, String> {
    match method {
        "sync_subtitle" => {
            take!(args => url: String, headers: Headers, cues: Vec<[f32; 2]>, duration_sec: f32,
                info_hash: Option<String>, conf_min: Option<f32>, map_spec: Option<String>,
                from_start: Option<bool>, window_start_sec: Option<f32>,
                report_failures: Option<bool>, session_id: Option<String>,
                playback_clip: Option<bool>, sampled_only: Option<bool>);
            ok(sync_subtitle(
                url,
                headers,
                cues,
                duration_sec,
                info_hash,
                conf_min,
                map_spec,
                from_start,
                window_start_sec,
                report_failures,
                session_id,
                playback_clip,
                sampled_only,
            )
            .await?)
        }
        "subsync_cancel_session" => {
            take!(args => session_id: String);
            ok(analysis_control::subsync_cancel_session(session_id))
        }
        "subsync_trust_server" => {
            take!(args => url: String);
            url_guard::trust_server(&url);
            ok(())
        }
        "subsync_score_transform" => {
            take!(args => url: String, headers: Headers, cues: Vec<[f32; 2]>, duration_sec: f32,
                transform: ScoreTransform, validation: Option<bool>,
                exclude_window_ids: Option<Vec<String>>,
                validation_windows: Option<Vec<RequestedValidationWindow>>,
                validation_provenance: Option<String>, map_spec: Option<String>,
                session_id: Option<String>);
            ok(scorer::subsync_score_transform(
                url,
                headers,
                cues,
                duration_sec,
                transform,
                validation,
                exclude_window_ids,
                validation_windows,
                validation_provenance,
                map_spec,
                session_id,
            )
            .await?)
        }
        "subsync_preflight_candidates" => {
            take!(args => url: String, headers: Headers, duration_sec: f32,
                candidates: Vec<PreflightCandidateInput>, map_spec: Option<String>,
                session_id: Option<String>);
            ok(scorer::subsync_preflight_candidates(
                url,
                headers,
                duration_sec,
                candidates,
                map_spec,
                session_id,
            )
            .await?)
        }
        "subsync_embedded_reference" => {
            take!(args => source: String, headers: Headers, stream_index: u32,
                windows: Vec<embedded_reference::ReferenceWindow>, session_id: Option<String>);
            ok(embedded_reference::subsync_embedded_reference(
                source,
                headers,
                stream_index,
                windows,
                session_id,
            )
            .await?)
        }
        "subsync_prepare_cache_audio" => {
            take!(args => input: String, map_spec: Option<String>, session_id: Option<String>,
                anchor_input: String, requested_end_sec: f64, anchor_end_sec: f64,
                embedded_subtitles: Option<bool>);
            ok(cache_audio::subsync_prepare_cache_audio(
                input,
                map_spec,
                session_id,
                anchor_input,
                requested_end_sec,
                anchor_end_sec,
                embedded_subtitles,
            )
            .await?)
        }
        "subsync_playback_speech" => {
            take!(args => path: String, session_id: Option<String>);
            ok(playback_vad::subsync_playback_speech(path, session_id).await?)
        }
        "subtitle_extract" => {
            take!(args => source: String, stream_index: Option<u32>, headers: Headers);
            ok(crate::sub_extract::subtitle_extract(source, stream_index, headers).await?)
        }
        "vad_speech_window" => {
            take!(args => url: String, headers: Headers, start_sec: f32, len_sec: f32,
                map_spec: Option<String>);
            ok(drift_vad::vad_speech_window(url, headers, start_sec, len_sec, map_spec).await?)
        }
        "audio_probe_tracks" => {
            take!(args => url: String, headers: Headers, sub_lang: String);
            ok(audio_tracks::audio_probe_tracks(url, headers, sub_lang).await?)
        }
        "compute_moviehash" => {
            take!(args => url: String, headers: Headers, size: Option<u64>);
            ok(moviehash::compute_moviehash(url, headers, size).await?)
        }
        _ if method.starts_with("torrent_") => Box::pin(torrents(method, args)).await,
        _ if method.starts_with("moonshine_") => Box::pin(moonshine(app, method, args)).await,
        _ => unknown(method),
    }
}

async fn torrents(method: &str, args: &str) -> Result<Value, String> {
    match method {
        "torrent_sync_availability" => {
            take!(args => info_hash: String, file_idx: usize, duration_sec: f32);
            ok(torrent_sync::torrent_sync_availability(info_hash, file_idx, duration_sec).await?)
        }
        "torrent_sync_subtitle" => {
            take!(args => info_hash: String, file_idx: usize, url: String, headers: Headers,
                cues: Vec<[f32; 2]>, duration_sec: f32, conf_min: Option<f32>,
                want_late: Option<bool>, position_sec: Option<f32>, map_spec: Option<String>,
                sampled_only: Option<bool>);
            ok(torrent_sync::torrent_sync_subtitle(
                info_hash,
                file_idx,
                url,
                headers,
                cues,
                duration_sec,
                conf_min,
                want_late,
                position_sec,
                map_spec,
                sampled_only,
            )
            .await?)
        }
        "torrent_score_transform" => {
            take!(args => info_hash: String, file_idx: usize, url: String, headers: Headers,
                cues: Vec<[f32; 2]>, duration_sec: f32, offset_sec: f32, ratio: f32,
                position_sec: Option<f32>, validation: Option<bool>,
                exclude_window_ids: Option<Vec<String>>,
                validation_windows: Option<Vec<RequestedValidationWindow>>,
                validation_provenance: Option<String>, map_spec: Option<String>);
            ok(torrent_sync::torrent_score_transform(
                info_hash,
                file_idx,
                url,
                headers,
                cues,
                duration_sec,
                offset_sec,
                ratio,
                position_sec,
                validation,
                exclude_window_ids,
                validation_windows,
                validation_provenance,
                map_spec,
            )
            .await?)
        }
        _ => unknown(method),
    }
}

async fn moonshine(app: &AppHandle, method: &str, args: &str) -> Result<Value, String> {
    let app = app.clone();
    match method {
        "moonshine_runtime_install" => ok(moonshine::moonshine_runtime_install(app).await?),
        "moonshine_model_status" | "moonshine_model_download" | "moonshine_model_remove" => {
            take!(args => language: String);
            ok(match method {
                "moonshine_model_status" => moonshine::moonshine_model_status(app, language).await?,
                "moonshine_model_download" => {
                    moonshine::moonshine_model_download(app, language).await?
                }
                _ => moonshine::moonshine_model_remove(app, language).await?,
            })
        }
        "moonshine_transcribe_windows" => {
            take!(args => url: String, headers: Headers, duration_sec: f32,
                sub_lang: Option<String>, probe_count: Option<usize>, window_sec: Option<f32>,
                map_spec: Option<String>, session_id: Option<String>);
            ok(moonshine::moonshine_transcribe_windows(
                app,
                url,
                headers,
                duration_sec,
                sub_lang,
                probe_count,
                window_sec,
                map_spec,
                session_id,
            )
            .await?)
        }
        _ => unknown(method),
    }
}
