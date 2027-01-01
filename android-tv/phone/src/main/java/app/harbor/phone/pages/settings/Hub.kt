package app.harbor.phone.pages.settings

import app.harbor.core.base.Words
import app.harbor.core.base.tr
import app.harbor.core.base.trKey
import app.harbor.tv.PhoneSettings

/** The tiles of one group, under its name. */
data class HubGroup(val title: String, val ids: List<String>)

/** What the first page of Settings holds: the shortcuts, and the tiles by group (the iPhone's `SettingsHub`). */
object SettingsHub {
    val shortcuts = listOf("profiles", "addons", "trackers")

    fun groups(stremio: Boolean): List<HubGroup> = listOf(
        HubGroup(trKey("While you watch"), listOf("playback", "subtitles", "languages", "home", "titles")),
        HubGroup(trKey("Connected"), listOfNotNull("harbor", "stremio".takeIf { stremio }, "sources", "metadata")),
        HubGroup(trKey("This device"), listOf("storage", "usage", "advanced", "about")),
    )

    /** The tile that takes a whole row, so that the others pair up. */
    fun wide(ids: List<String>): String? = ids.firstOrNull().takeIf { ids.size % 2 == 1 }

    fun columns(widthDp: Int, bigText: Boolean): Int = if (bigText) 1 else if (widthDp >= 700) 4 else 2

    /** The tiles row by row. */
    fun rows(ids: List<String>, columns: Int): List<List<String>> {
        if (columns < 2) return ids.map { listOf(it) }
        val first = wide(ids)
        return listOfNotNull(first?.let { listOf(it) }) + ids.drop(if (first == null) 0 else 1).chunked(columns)
    }

    /** What a tile says under its name: only what is short and true without measuring anything. */
    fun now(id: String, s: PhoneSettings, f: SettingsFacts, username: String?, version: String): String? = when (id) {
        "playback" -> tr(if (s.instantPlay.value) "Instant" else "Pick a source")
        "subtitles" -> if (s.subtitlesOffByDefault.value) tr("Off") else s.preferredSubLangs.value.firstOrNull()?.let { languageLabel(it, f.language) }
        "languages" -> Words.languages.firstOrNull { it.code == f.language }?.nativeLabel
        "harbor" -> username?.let { "\u200E@" + it.lowercase() }
        "sources" -> tr(if (s.streamSort.value == "addon") "Addon order" else "Loaf ranking")
        "metadata" -> "TMDB".takeIf { f.hasTmdb }
        "about" -> version
        else -> null
    }
}
