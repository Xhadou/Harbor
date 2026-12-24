/// The flag beside a country or a language in Settings' lists (flag.tsx).
public enum Flags {
    /// "US" → the flag's two letters.
    public static func region(_ code: String) -> String? {
        let c = code.uppercased()
        guard c.count == 2, c.unicodeScalars.allSatisfy({ ("A"..."Z").contains($0) }) else { return nil }
        return String(String.UnicodeScalarView(c.unicodeScalars.compactMap { Unicode.Scalar(0x1F1E6 + $0.value - 65) }))
    }

    public static func language(_ stored: String) -> String? {
        stored == "Welsh" ? "\u{1F3F4}\u{E0067}\u{E0062}\u{E0077}\u{E006C}\u{E0073}\u{E007F}" : places[stored].flatMap(region)
    }

    private static let places = [
        "English": "US", "Italian": "IT", "Russian": "RU", "Hindi": "IN", "Spanish": "ES", "Spanish (Latin America)": "MX", "Korean": "KR", "Japanese": "JP", "Chinese": "CN",
        "Portuguese": "PT", "Portuguese (Brazil)": "BR", "German": "DE", "French": "FR", "Turkish": "TR", "Arabic": "SA", "Czech": "CZ", "Danish": "DK", "Finnish": "FI",
        "Hebrew": "IL", "Hungarian": "HU", "Dutch": "NL", "Norwegian": "NO", "Polish": "PL", "Romanian": "RO", "Swedish": "SE", "Thai": "TH", "Ukrainian": "UA", "Vietnamese": "VN",
        "Indonesian": "ID", "Greek": "GR", "Tamil": "IN", "Telugu": "IN", "Malayalam": "IN", "Kannada": "IN", "Bengali": "BD", "Marathi": "IN", "Gujarati": "IN", "Punjabi": "IN",
        "Urdu": "PK", "Odia": "IN", "Assamese": "IN", "Nepali": "NP", "Sinhala": "LK", "Malay": "MY", "Filipino": "PH", "Burmese": "MM", "Khmer": "KH", "Lao": "LA", "Persian": "IR",
        "Pashto": "AF", "Azerbaijani": "AZ", "Georgian": "GE", "Armenian": "AM", "Kazakh": "KZ", "Uzbek": "UZ", "Bulgarian": "BG", "Serbian": "RS", "Croatian": "HR", "Bosnian": "BA",
        "Slovak": "SK", "Slovenian": "SI", "Lithuanian": "LT", "Latvian": "LV", "Estonian": "EE", "Icelandic": "IS", "Irish": "IE", "Catalan": "ES", "Basque": "ES", "Galician": "ES",
        "Maltese": "MT", "Albanian": "AL", "Macedonian": "MK", "Belarusian": "BY", "Swahili": "TZ", "Amharic": "ET", "Afrikaans": "ZA", "Hausa": "NG", "Yoruba": "NG", "Igbo": "NG", "Zulu": "ZA",
    ]
}
