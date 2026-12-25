// Windows shows playback in its media panel and sends the media keys back through it. macOS
// publishes nothing: there the commands do nothing and stay registered because the page
// reports playback state through them.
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
    #[cfg(windows)]
    {
        let _ = (volume, media_type, album);
        crate::media_controls_win::update(
            playing,
            &title,
            &subtitle,
            art_url.as_deref(),
            duration_sec,
            position_sec,
        );
    }
    #[cfg(not(windows))]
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
    #[cfg(windows)]
    crate::media_controls_win::seeked(position_sec);
    #[cfg(not(windows))]
    let _ = position_sec;
}

#[tauri::command]
pub fn media_controls_clear() {
    #[cfg(windows)]
    crate::media_controls_win::clear();
}
