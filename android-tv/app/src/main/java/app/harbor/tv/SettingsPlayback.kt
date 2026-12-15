package app.harbor.tv

import androidx.compose.runtime.Composable

/** Playback: what plays next, skipping, and how the picture and sound start. */
@Composable
internal fun PlaybackPage(model: AppModel, at: SettingsStep?, nav: SettingsNav) {
    when (at?.key) {
        null -> PlaybackTop(model)
        else -> GonePage(nav)
    }
}

@Composable
private fun PlaybackTop(model: AppModel) {
    val macAuto = model.macAutoPlay()
    val following = model.tvSettings.autoPlay(model.active?.syncId ?: "device") == null
    ToggleRow(
        "Next episode", "Starts by itself when an episode ends" + if (following && macAuto != null) ", as on your Mac" else "",
        model.autoPlayNext(),
    ) { model.setAutoPlayNext(it) }
    SettingRow(
        "Trailers while browsing",
        if (model.tvSettings.trailers == TrailerMode.Off) "The Trailer button on a title still plays one" else "In the hero, an opened card and behind a title",
        model.tvSettings.trailers.label,
    ) { model.tvSettings.nextTrailers() }
}
