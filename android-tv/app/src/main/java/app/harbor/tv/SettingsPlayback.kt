package app.harbor.tv

import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull

/*
 * Playback: what plays next, skipping, and how the picture and sound start. These are the
 * profile's (the Mac's field names), saved with it; trailers are this TV's own.
 */

@Composable
internal fun PlaybackPage(model: AppModel, at: SettingsStep?, nav: SettingsNav) {
    when (at?.key) {
        null -> PlaybackTop(model, nav)
        "skipping" -> SkippingPage(model)
        "sound" -> SoundPage(model)
        "watched" -> WatchedPage(model, nav)
        "watched-titles" -> WatchedPointPage(model, nav, TITLES_WATCHED)
        "watched-anime" -> WatchedPointPage(model, nav, ANIME_WATCHED)
        else -> GonePage(nav)
    }
    SaveNote(model)
}

@Composable
private fun PlaybackTop(model: AppModel, nav: SettingsNav) {
    ToggleRow("Next episode", "Starts by itself when an episode ends", model.autoPlayNext()) {
        model.setSetting("autoPlayNextEpisode" to JsonPrimitive(it))
    }
    ChoiceRow(
        "Next episode prompt",
        "When the Up Next card appears before an episode ends, when the credits' timing isn't known. With a timing, it appears as the credits start",
        LEADS, model.nextEpisodeLeadSec().takeIf { it in LEADS } ?: -1, ::leadLabel,
    ) { model.setSetting("nextEpisodeLeadSec" to JsonPrimitive(it)) }
    PageRow("Skipping", "Intros, recaps and credits", skippingSummary(model), nav, SettingsStep("skipping", "Skipping"))
    PageRow("Counts as watched", "How far into something you have to be", watchedSummary(model), nav, SettingsStep("watched", "Counts as watched"))
    ChoiceRow("Picture", "How the picture fills the screen", Fit.entries, model.fit(), { it.label }) {
        model.setSetting("cropMode" to JsonPrimitive(it.key))
    }
    PageRow("Sound", "Sound profile and even loudness", model.soundProfile().label, nav, SettingsStep("sound", "Sound"))
    ChoiceRow("Speed", "Where every video starts; a show you changed keeps its own", SPEEDS, model.defaultSpeed().let { s -> SPEEDS.firstOrNull { it == s } ?: 1f }, ::startSpeed) {
        model.setSetting("defaultPlaybackSpeed" to JsonPrimitive(it.toDouble()))
    }
    SettingRow(
        "Trailers while browsing",
        if (model.tvSettings.trailers == TrailerMode.Off) "The Trailer button on a title still plays one" else "In the hero, an opened card and behind a title",
        model.tvSettings.trailers.label,
    ) { model.tvSettings.nextTrailers() }
}

/** The Mac's choices (up-next-tab.tsx): -1 is Auto, 4% of the episode within 15 to 45 s; 0 is off. */
private val LEADS = listOf(-1, 0, 30, 45, 60, 90, 120)

private fun leadLabel(sec: Int) = when (sec) {
    -1 -> "Auto"
    0 -> "Off"
    60 -> "1 min"
    90 -> "1.5 min"
    120 -> "2 min"
    else -> "$sec s"
}

private fun startSpeed(s: Float) = if (s == 1f) "Normal" else speedLabel(s)

private fun skippingSummary(model: AppModel): String {
    val auto = listOf("autoSkipIntro", "autoSkipRecap", "autoSkipOutro").count { model.settingOn(it, false) }
    return when {
        auto == 3 -> "All by itself"
        auto > 0 -> "Some by itself"
        model.settingOn("showSkipButton", true) -> "With a button"
        else -> "Off"
    }
}

@Composable
private fun SkippingPage(model: AppModel) {
    SettingsNote("Where Harbor knows where they are")
    ToggleRow("Skip intros", "Without asking", model.settingOn("autoSkipIntro", false)) { model.setSetting("autoSkipIntro" to JsonPrimitive(it)) }
    ToggleRow("Skip recaps", "Without asking", model.settingOn("autoSkipRecap", false)) { model.setSetting("autoSkipRecap" to JsonPrimitive(it)) }
    ToggleRow("Skip credits", "Without asking", model.settingOn("autoSkipOutro", false)) { model.setSetting("autoSkipOutro" to JsonPrimitive(it)) }
    val button = model.settingOn("showSkipButton", true)
    ToggleRow("Skip button", "Offers to skip what isn't skipped by itself", button) { model.setSetting("showSkipButton" to JsonPrimitive(it)) }
    // How long the button stays only means something while there is a button.
    SoftSwap(button) { shown ->
        if (shown) Column {
            val hide = (model.setting("skipButtonHideSec") as? JsonPrimitive)?.doubleOrNull?.toInt()?.takeIf { it in HIDE_AFTER } ?: 0
            ChoiceRow("Button stays", "Then goes, so a wrong one doesn't stay up", HIDE_AFTER, hide, { if (it == 0) "Until the part ends" else "$it seconds" }) {
                model.setSetting("skipButtonHideSec" to JsonPrimitive(it))
            }
        }
    }
}

/** The Mac's choices (intros-tab.tsx): 0 keeps it up for the whole part. */
private val HIDE_AFTER = listOf(0, 5, 10, 15, 30)

private fun watchedChoice(model: AppModel, field: String): Int? = watchedPercent(model.setting(field))?.let { Math.round(it).toInt() }

private fun pointLabel(percent: Int?) = when (percent) {
    null -> "Automatic"
    100 -> "The very end"
    else -> "$percent%"
}

private fun watchedSummary(model: AppModel): String {
    val titles = watchedChoice(model, TITLES_WATCHED)
    val anime = watchedChoice(model, ANIME_WATCHED)
    return if (titles == anime) pointLabel(titles) else "${pointLabel(titles)}, anime ${pointLabel(anime).replaceFirstChar(Char::lowercase)}"
}

@Composable
private fun WatchedPage(model: AppModel, nav: SettingsNav) {
    val titles = pointLabel(watchedChoice(model, TITLES_WATCHED))
    val anime = pointLabel(watchedChoice(model, ANIME_WATCHED))
    PageRow("Films and shows", "", titles, nav, SettingsStep("watched-titles", "Films and shows"), on = titles)
    PageRow("Anime", "Its endings and previews often start earlier", anime, nav, SettingsStep("watched-anime", "Anime"), on = anime)
    SettingsNote("Past this point it's ticked and leaves Continue Watching. Anything short of it carries on from where you stopped. The same on every device.")
}

@Composable
private fun WatchedPointPage(model: AppModel, nav: SettingsNav, field: String) {
    val now = watchedChoice(model, field)
    fun pick(percent: Int?) {
        model.setSetting(field to (percent?.let(::JsonPrimitive) ?: JsonNull))
        nav.up()
    }
    PointRow("Automatic", "Ticked after 70%, and leaves Continue Watching near the end", now == null) { pick(null) }
    WATCHED_POINTS.forEach { p -> PointRow(pointLabel(p), if (p == 100) "Only when it has played out" else "", now == p) { pick(p) } }
}

@Composable
private fun PointRow(label: String, about: String, chosen: Boolean, onPick: () -> Unit) =
    SettingRow(label, about, if (chosen) "Chosen" else null, key = label, onClick = onPick)

@Composable
private fun SoundPage(model: AppModel) {
    ChoiceRow("Sound profile", "How voices and bass come through", SoundProfile.entries, model.soundProfile(), { it.label }) {
        model.setSetting("audioProfile" to JsonPrimitive(it.key))
    }
    ToggleRow("Even out loudness", "Quiet voices up, loud scenes down", model.evenLoudness()) {
        model.setSetting("audioNormalize" to JsonPrimitive(it))
    }
}

/** Why the last change didn't save, under the page it was made on. */
@Composable
internal fun SaveNote(model: AppModel) {
    val note = model.settingsNote
    androidx.compose.runtime.LaunchedEffect(note) {
        if (note != null) { kotlinx.coroutines.delay(8_000); if (model.settingsNote == note) model.settingsNote = null }
    }
    SoftSwap(note) { if (it != null) SettingsNote(it) }
}
