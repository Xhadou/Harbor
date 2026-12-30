package app.harbor.phone.pages.settings

import app.harbor.tv.langKey
import java.util.Locale

/** A stored language's name in the words of [language]; one with a region keeps its stored name. */
internal fun languageLabel(stored: String, language: String): String {
    if (language == "en" || '(' in stored || ' ' in stored) return stored
    val key = langKey(stored)
    if (key == "und") return stored
    val locale = Locale.forLanguageTag(language)
    val name = Locale.forLanguageTag(key).getDisplayLanguage(locale)
    return if (name.isEmpty() || name == key) stored else name.replaceFirstChar { it.titlecase(locale) }
}

/** The flag beside a country or a language in Settings' lists (flag.tsx). */
internal object Flags {
    /** "US" as the flag's two letters. */
    fun region(code: String): String? {
        val c = code.uppercase()
        if (c.length != 2 || c.any { it !in 'A'..'Z' }) return null
        return c.map { String(Character.toChars(0x1F1E6 + (it - 'A'))) }.joinToString("")
    }

    fun language(stored: String): String? =
        if (stored == "Welsh") "\uD83C\uDFF4\uDB40\uDC67\uDB40\uDC62\uDB40\uDC77\uDB40\uDC6C\uDB40\uDC73\uDB40\uDC7F" else places[stored]?.let(::region)

    private val places = mapOf(
        "English" to "US", "Italian" to "IT", "Russian" to "RU", "Hindi" to "IN", "Spanish" to "ES", "Spanish (Latin America)" to "MX",
        "Korean" to "KR", "Japanese" to "JP", "Chinese" to "CN", "Portuguese" to "PT", "Portuguese (Brazil)" to "BR", "German" to "DE",
        "French" to "FR", "Turkish" to "TR", "Arabic" to "SA", "Czech" to "CZ", "Danish" to "DK", "Finnish" to "FI",
        "Hebrew" to "IL", "Hungarian" to "HU", "Dutch" to "NL", "Norwegian" to "NO", "Polish" to "PL", "Romanian" to "RO",
        "Swedish" to "SE", "Thai" to "TH", "Ukrainian" to "UA", "Vietnamese" to "VN", "Indonesian" to "ID", "Greek" to "GR",
        "Tamil" to "IN", "Telugu" to "IN", "Malayalam" to "IN", "Kannada" to "IN", "Bengali" to "BD", "Marathi" to "IN",
        "Gujarati" to "IN", "Punjabi" to "IN", "Urdu" to "PK", "Odia" to "IN", "Assamese" to "IN", "Nepali" to "NP",
        "Sinhala" to "LK", "Malay" to "MY", "Filipino" to "PH", "Burmese" to "MM", "Khmer" to "KH", "Lao" to "LA",
        "Persian" to "IR", "Pashto" to "AF", "Azerbaijani" to "AZ", "Georgian" to "GE", "Armenian" to "AM", "Kazakh" to "KZ",
        "Uzbek" to "UZ", "Bulgarian" to "BG", "Serbian" to "RS", "Croatian" to "HR", "Bosnian" to "BA", "Slovak" to "SK",
        "Slovenian" to "SI", "Lithuanian" to "LT", "Latvian" to "LV", "Estonian" to "EE", "Icelandic" to "IS", "Irish" to "IE",
        "Catalan" to "ES", "Basque" to "ES", "Galician" to "ES", "Maltese" to "MT", "Albanian" to "AL", "Macedonian" to "MK",
        "Belarusian" to "BY", "Swahili" to "TZ", "Amharic" to "ET", "Afrikaans" to "ZA", "Hausa" to "NG", "Yoruba" to "NG",
        "Igbo" to "NG", "Zulu" to "ZA",
    )
}
