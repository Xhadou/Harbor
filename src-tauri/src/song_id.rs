use serde::Serialize;

#[derive(Serialize)]
pub struct SongResult {
    pub title: String,
    pub artist: String,
    pub album: String,
    pub artwork: String,
    pub link: String,
}

// Recording Harbor's own audio is not available on macOS. The commands stay registered so
// the page can ask and show this answer.
const UNSUPPORTED: &str = "Song identification is not available on macOS";

#[tauri::command]
pub async fn recognize_now_playing(
    api_token: String,
    seconds: Option<u32>,
) -> Result<Option<SongResult>, String> {
    let _ = (api_token, seconds);
    Err(UNSUPPORTED.into())
}

#[tauri::command]
pub async fn recognize_now_playing_ai(
    api_key: String,
    model: Option<String>,
    seconds: Option<u32>,
) -> Result<Option<SongResult>, String> {
    let _ = (api_key, model, seconds);
    Err(UNSUPPORTED.into())
}
