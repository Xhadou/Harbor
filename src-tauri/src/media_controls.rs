// Playback state is not published to the system on macOS, so these commands do nothing.
// They stay registered because the page reports playback state through them.
#[tauri::command]
pub fn media_controls_update(
    playing: bool,
    title: String,
    subtitle: String,
    art_url: Option<String>,
    duration_sec: Option<f64>,
    position_sec: Option<f64>,
    volume: Option<f64>,
    media_type: String,
    album: Option<String>,
) {
    let _ = (
        playing,
        title,
        subtitle,
        art_url,
        duration_sec,
        position_sec,
        volume,
        media_type,
        album,
    );
}

#[tauri::command]
pub fn media_controls_seeked(position_sec: f64) {
    let _ = position_sec;
}

#[tauri::command]
pub fn media_controls_clear() {}
