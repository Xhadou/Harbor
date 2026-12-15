package app.harbor.tv

import androidx.compose.runtime.Composable
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonPrimitive

/*
 * Languages & subtitles: the languages Harbor looks for, in order, and how subtitles look. The
 * lists are the profile's (preferredAudioLangs, preferredSubLangs, by the Mac's language names);
 * the look is this TV's own.
 */

@Composable
internal fun LanguagesPage(model: AppModel, at: SettingsStep?, nav: SettingsNav) {
    val key = at?.key
    when {
        key == null -> LanguagesTop(model, nav)
        key == "look" -> SubtitleLook(model)
        key.startsWith("add:") -> LangList.of(key.removePrefix("add:"))?.let { AddLanguage(model, nav, it) } ?: GonePage(nav)
        key.startsWith("lang:") -> {
            val list = LangList.of(key.removePrefix("lang:").substringBefore(':'))
            val name = key.substringAfter(':').substringAfter(':')
            if (list != null && name in model.langList(list.field)) OneLanguage(model, nav, list, name) else GonePage(nav)
        }
        else -> LangList.of(key)?.let { LanguageList(model, nav, it) } ?: GonePage(nav)
    }
    SaveNote(model)
}

/** The two ordered lists, by the step key that opens them. */
private enum class LangList(val key: String, val field: String, val title: String) {
    Audio("audio", "preferredAudioLangs", "Audio languages"),
    Subs("subs", "preferredSubLangs", "Subtitle languages");

    companion object { fun of(key: String) = entries.firstOrNull { it.key == key } }
}

@Composable
private fun LanguagesTop(model: AppModel, nav: SettingsNav) {
    PageRow("Audio languages", "The first one a title has plays", summary(model.langList(LangList.Audio.field)), nav, SettingsStep("audio", "Audio languages"))
    PageRow("Subtitle languages", "The first one a title has shows", summary(model.langList(LangList.Subs.field)), nav, SettingsStep("subs", "Subtitle languages"))
    ToggleRow(
        "Subtitles off by default", "Turn them on from the player when you want them",
        model.settingOn("subtitlesOffByDefault", false),
    ) { model.setSetting("subtitlesOffByDefault" to JsonPrimitive(it)) }
    PageRow(
        "Subtitle look", "Size and background, for every video on this TV",
        model.tvSettings.subSize.label, nav, SettingsStep("look", "Subtitle look"),
    )
}

private fun summary(langs: List<String>): String =
    langs.take(2).joinToString(", ", transform = ::langLabel) + if (langs.size > 2) " +${langs.size - 2}" else ""

private fun langLabel(name: String) = if (name == ORIGINAL) "Original language" else name

@Composable
private fun LanguageList(model: AppModel, nav: SettingsNav, list: LangList) {
    val langs = model.langList(list.field)
    langs.forEachIndexed { i, name ->
        PageRow(
            langLabel(name),
            when {
                i == 0 -> "First choice"
                name == ORIGINAL -> "The language the title was made in"
                else -> ""
            },
            null, nav, SettingsStep("lang:${list.key}:$name", langLabel(name)), key = "lang:$name",
        )
    }
    PageRow("Add a language", "", null, nav, SettingsStep("add:${list.key}", "Add a language"), key = "add")
}

@Composable
private fun OneLanguage(model: AppModel, nav: SettingsNav, list: LangList, name: String) {
    val langs = model.langList(list.field)
    val i = langs.indexOf(name)
    fun save(next: List<String>) = model.setSetting(list.field to JsonArray(next.map(::JsonPrimitive)))
    SettingsNote("${ordinal(i + 1)} of ${langs.size}")
    // Every row stays pressable at the ends, so the focus never finds itself on a row that went still.
    SettingRow("Move up", if (i == 0) "It's first already" else "", null, key = "up") {
        if (i > 0) save(langs.toMutableList().apply { add(i - 1, removeAt(i)) })
    }
    SettingRow("Move down", if (i == langs.lastIndex) "It's last already" else "", null, key = "down") {
        if (i < langs.lastIndex) save(langs.toMutableList().apply { add(i + 1, removeAt(i)) })
    }
    SettingRow("Remove", if (langs.size == 1) "One language always stays" else "", null, key = "remove") {
        if (langs.size > 1) { save(langs - name); nav.up() }
    }
}

private fun ordinal(n: Int) = n.toString() + when {
    n % 100 in 11..13 -> "th"
    n % 10 == 1 -> "st"
    n % 10 == 2 -> "nd"
    n % 10 == 3 -> "rd"
    else -> "th"
}

@Composable
private fun AddLanguage(model: AppModel, nav: SettingsNav, list: LangList) {
    val langs = model.langList(list.field)
    val offered = (if (list == LangList.Audio) listOf(ORIGINAL) else emptyList()) + MAC_LANGUAGES
    offered.filter { it !in langs }.forEach { name ->
        SettingRow(langLabel(name), if (name == ORIGINAL) "The language the title was made in" else "", null, key = "add:$name") {
            model.setSetting(list.field to JsonArray((langs + name).map(::JsonPrimitive)))
            nav.up()
        }
    }
}

@Composable
private fun SubtitleLook(model: AppModel) {
    SettingRow("Size", "For every video on this TV", model.tvSettings.subSize.label) { model.tvSettings.nextSubSize() }
    SettingRow(
        "Background",
        if (model.tvSettings.subBackground == SubBackground.Standard) "As your TV's caption settings have it" else "Behind the words",
        model.tvSettings.subBackground.label,
    ) { model.tvSettings.nextSubBackground() }
}

/** The Mac's language names (subtitles/language.ts), which its lists hold. */
internal val MAC_LANGUAGES = listOf(
    "English", "Spanish", "Spanish (Latin America)", "French", "German", "Italian", "Japanese", "Korean", "Chinese", "Russian",
    "Portuguese", "Portuguese (Brazil)", "Arabic", "Hindi", "Thai", "Vietnamese", "Turkish", "Polish", "Dutch", "Swedish",
    "Norwegian", "Danish", "Finnish", "Hebrew", "Indonesian", "Czech", "Greek", "Hungarian", "Romanian", "Ukrainian",
    "Tamil", "Telugu", "Malayalam", "Kannada", "Bengali", "Marathi", "Gujarati", "Punjabi", "Urdu", "Odia",
    "Assamese", "Nepali", "Sinhala", "Malay", "Filipino", "Burmese", "Khmer", "Lao", "Persian", "Pashto",
    "Kurdish", "Azerbaijani", "Georgian", "Armenian", "Kazakh", "Uzbek", "Bulgarian", "Serbian", "Croatian", "Bosnian",
    "Slovak", "Slovenian", "Lithuanian", "Latvian", "Estonian", "Icelandic", "Irish", "Catalan", "Basque", "Galician",
    "Welsh", "Maltese", "Albanian", "Macedonian", "Belarusian", "Swahili", "Amharic", "Afrikaans", "Hausa", "Yoruba",
    "Igbo", "Zulu",
)
