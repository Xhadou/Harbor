package app.harbor.tv

import java.util.Locale

/** ISO 639-2 bibliographic codes that Java only knows by their terminology twins. */
private val Bibliographic = mapOf(
    "fre" to "fra", "ger" to "deu", "chi" to "zho", "dut" to "nld", "gre" to "ell", "per" to "fas", "rum" to "ron",
    "cze" to "ces", "slo" to "slk", "alb" to "sqi", "arm" to "hye", "baq" to "eus", "bur" to "mya", "geo" to "kat",
    "ice" to "isl", "mac" to "mkd", "mao" to "mri", "may" to "msa", "wel" to "cym", "tib" to "bod",
)

private val ThreeToTwo: Map<String, String> by lazy {
    Locale.getISOLanguages().mapNotNull { l -> runCatching { Locale(l).isO3Language to l }.getOrNull() }.toMap()
}

/** One key per language, whatever the source wrote: "eng", "en", "en-US" and "English" agree. */
internal fun langKey(code: String?): String {
    val c = code?.trim()?.lowercase()?.replace('_', '-').orEmpty()
    if (c.isEmpty() || c == "und" || c == "unknown") return "und"
    if (c == "pob" || c == "pt-br" || c == "ptbr" || c.contains("brazil")) return "pt-BR"
    if (c == "zht" || c == "zh-tw" || c == "zh-hant" || c == "chinese (traditional)") return "zh-TW"
    val base = c.substringBefore('-')
    if (base.length == 2) return base
    if (base.length == 3) return ThreeToTwo[Bibliographic[base] ?: base] ?: base
    // A name ("English"): find the language it names.
    return Locale.getISOLanguages().firstOrNull { Locale(it).getDisplayLanguage(Locale.ENGLISH).equals(c, true) } ?: c
}

internal fun langName(key: String): String = when (key) {
    "und" -> "Unknown language"
    "pt-BR" -> "Portuguese (Brazil)"
    "zh-TW" -> "Chinese (Traditional)"
    else -> Locale.forLanguageTag(key).getDisplayLanguage(Locale.getDefault())
        .takeIf { it.isNotBlank() && !it.equals(key, true) }?.replaceFirstChar { it.uppercase() } ?: key.uppercase()
}

/** The languages that come first: the TV's own, then English. */
internal fun preferredLangs(): List<String> = listOf(langKey(Locale.getDefault().language), "en").distinct()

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
