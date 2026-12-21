import Foundation

/// The languages Settings offers for sound, subtitles and sources, by the names every Harbor app
/// stores (ALL_LANGUAGE_NAMES in subtitles/language.ts).
public let settingsLanguages: [String] = [
    "English", "Spanish", "Spanish (Latin America)", "French", "German", "Italian", "Japanese", "Korean", "Chinese", "Russian",
    "Portuguese", "Portuguese (Brazil)", "Arabic", "Hindi", "Thai", "Vietnamese", "Turkish", "Polish", "Dutch", "Swedish",
    "Norwegian", "Danish", "Finnish", "Hebrew", "Indonesian", "Czech", "Greek", "Hungarian", "Romanian", "Ukrainian", "Tamil",
    "Telugu", "Malayalam", "Kannada", "Bengali", "Marathi", "Gujarati", "Punjabi", "Urdu", "Odia", "Assamese", "Nepali",
    "Sinhala", "Malay", "Filipino", "Burmese", "Khmer", "Lao", "Persian", "Pashto", "Kurdish", "Azerbaijani", "Georgian",
    "Armenian", "Kazakh", "Uzbek", "Bulgarian", "Serbian", "Croatian", "Bosnian", "Slovak", "Slovenian", "Lithuanian", "Latvian",
    "Estonian", "Icelandic", "Irish", "Catalan", "Basque", "Galician", "Welsh", "Maltese", "Albanian", "Macedonian", "Belarusian",
    "Swahili", "Amharic", "Afrikaans", "Hausa", "Yoruba", "Igbo", "Zulu",
]

/// The languages of Harbor itself (i18n/languages.ts), each in its own words.
public let appLanguages: [(code: String, native: String)] = [
    ("en", "English"),
    ("ar", "العربية"),
    ("zh", "简体中文"),
    ("fr", "Français"),
    ("de", "Deutsch"),
    ("hi", "हिन्दी"),
    ("id", "Bahasa Indonesia"),
    ("it", "Italiano"),
    ("ja", "日本語"),
    ("ko", "한국어"),
    ("pl", "Polski"),
    ("pt", "Português"),
    ("ru", "Русский"),
    ("es", "Español"),
    ("tr", "Türkçe"),
    ("vi", "Tiếng Việt"),
]

/// A stored language's name in the words of `language`; one with a region keeps its stored name.
public func languageLabel(_ stored: String, language: String) -> String {
    if language == "en" || stored.contains("(") || stored.contains(" ") { return stored }
    let key = langKey(stored)
    guard key != "und", let name = Locale(identifier: language).localizedString(forLanguageCode: key) else { return stored }
    return name.prefix(1).uppercased() + name.dropFirst()
}
