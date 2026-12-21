import Foundation

/// The spoken languages a source names, by word, by flag emoji and by two-letter code.
enum StreamLanguages {
    private static let tokens: [String: String] = [
        "ENG": "English",
        "ENGLISH": "English",
        "ITA": "Italian",
        "ITALIAN": "Italian",
        "RUS": "Russian",
        "RUSSIAN": "Russian",
        "HIN": "Hindi",
        "HINDI": "Hindi",
        "ESP": "Spanish",
        "SPA": "Spanish",
        "SPANISH": "Spanish",
        "LAT": "Spanish (Latin America)",
        "LATINO": "Spanish (Latin America)",
        "LATAM": "Spanish (Latin America)",
        "CASTELLANO": "Spanish",
        "KOR": "Korean",
        "KOREAN": "Korean",
        "JPN": "Japanese",
        "JAPANESE": "Japanese",
        "JAP": "Japanese",
        "CHN": "Chinese",
        "CHI": "Chinese",
        "CHINESE": "Chinese",
        "ZHO": "Chinese",
        "MAN": "Chinese",
        "MANDARIN": "Chinese",
        "CANTONESE": "Chinese",
        "POR": "Portuguese",
        "PORTUGUESE": "Portuguese",
        "PTBR": "Portuguese",
        "DUBLADO": "Portuguese",
        "GER": "German",
        "GERMAN": "German",
        "DEU": "German",
        "FRA": "French",
        "FRENCH": "French",
        "FRE": "French",
        "VFF": "French",
        "VFQ": "French",
        "VOSTFR": "French",
        "TUR": "Turkish",
        "TURKISH": "Turkish",
        "ARA": "Arabic",
        "ARABIC": "Arabic",
        "TAM": "Tamil",
        "TAMIL": "Tamil",
        "TEL": "Telugu",
        "TELUGU": "Telugu",
        "CES": "Czech",
        "CZECH": "Czech",
        "CZE": "Czech",
        "DAN": "Danish",
        "DANISH": "Danish",
        "FIN": "Finnish",
        "FINNISH": "Finnish",
        "HEB": "Hebrew",
        "HEBREW": "Hebrew",
        "HUN": "Hungarian",
        "HUNGARIAN": "Hungarian",
        "NLD": "Dutch",
        "DUTCH": "Dutch",
        "DUT": "Dutch",
        "NOR": "Norwegian",
        "NORWEGIAN": "Norwegian",
        "POL": "Polish",
        "POLISH": "Polish",
        "RON": "Romanian",
        "ROMANIAN": "Romanian",
        "ROM": "Romanian",
        "SWE": "Swedish",
        "SWEDISH": "Swedish",
        "THA": "Thai",
        "THAI": "Thai",
        "UKR": "Ukrainian",
        "UKRAINIAN": "Ukrainian",
        "VIE": "Vietnamese",
        "VIETNAMESE": "Vietnamese",
    ]

    private static let flagLanguages: [String: String] = [
        "US": "English",
        "GB": "English",
        "CA": "English",
        "AU": "English",
        "NZ": "English",
        "IE": "English",
        "ES": "Spanish",
        "MX": "Spanish",
        "AR": "Spanish",
        "CO": "Spanish",
        "PE": "Spanish",
        "CL": "Spanish",
        "IT": "Italian",
        "DE": "German",
        "AT": "German",
        "CH": "German",
        "FR": "French",
        "BE": "French",
        "LU": "French",
        "JP": "Japanese",
        "KR": "Korean",
        "KP": "Korean",
        "CN": "Chinese",
        "HK": "Chinese",
        "TW": "Chinese",
        "SG": "Chinese",
        "PT": "Portuguese",
        "BR": "Portuguese",
        "RU": "Russian",
        "BY": "Russian",
        "IN": "Hindi",
        "PK": "Hindi",
        "SA": "Arabic",
        "AE": "Arabic",
        "EG": "Arabic",
        "IQ": "Arabic",
        "JO": "Arabic",
        "KW": "Arabic",
        "LB": "Arabic",
        "MA": "Arabic",
        "QA": "Arabic",
        "SY": "Arabic",
        "TN": "Arabic",
        "IL": "Hebrew",
        "TR": "Turkish",
        "NL": "Dutch",
        "NO": "Norwegian",
        "PL": "Polish",
        "RO": "Romanian",
        "MD": "Romanian",
        "SE": "Swedish",
        "DK": "Danish",
        "FI": "Finnish",
        "CZ": "Czech",
        "HU": "Hungarian",
        "TH": "Thai",
        "UA": "Ukrainian",
        "VN": "Vietnamese",
        "GR": "Greek",
        "ID": "Indonesian",
        "MY": "Malay",
        "PH": "Tagalog",
        "IR": "Persian",
    ]

    private static let pairLanguages: [String: String] = [
        "EN": "English",
        "GB": "English",
        "US": "English",
        "CA": "English",
        "AU": "English",
        "NZ": "English",
        "ES": "Spanish",
        "MX": "Spanish",
        "IT": "Italian",
        "DE": "German",
        "FR": "French",
        "PT": "Portuguese",
        "BR": "Portuguese",
        "RU": "Russian",
        "JA": "Japanese",
        "JP": "Japanese",
        "KO": "Korean",
        "KR": "Korean",
        "ZH": "Chinese",
        "CN": "Chinese",
        "TW": "Chinese",
        "HK": "Chinese",
        "HI": "Hindi",
        "AR": "Arabic",
        "SA": "Arabic",
        "AE": "Arabic",
        "EG": "Arabic",
        "TR": "Turkish",
        "NL": "Dutch",
        "PL": "Polish",
        "RO": "Romanian",
        "SV": "Swedish",
        "SE": "Swedish",
        "DA": "Danish",
        "FI": "Finnish",
        "CS": "Czech",
        "CZ": "Czech",
        "HU": "Hungarian",
        "TH": "Thai",
        "UK": "Ukrainian",
        "UA": "Ukrainian",
        "VI": "Vietnamese",
        "IL": "Hebrew",
        "HE": "Hebrew",
        "GR": "Greek",
        "ID": "Indonesian",
        "MY": "Malay",
        "PH": "Tagalog",
        "IR": "Persian",
        "FA": "Persian",
    ]

    private static let languageWords = JSRegex(
        #"\b(ENG(?:LISH)?|ITA(?:LIAN)?|RUS(?:SIAN)?|HIN(?:DI)?|ESP|SPA(?:NISH)?|LAT(?:INO|AM)?|CASTELLANO|KOR(?:EAN)?|JPN|JAPANESE|JAP|CHN|CHI(?:NESE)?|ZHO|MAN(?:DARIN)?|CANTONESE|POR(?:TUGUESE)?|PTBR|DUBLADO|GER(?:MAN)?|DEU|FRA|FRENCH|FRE|VFF|VFQ|VOSTFR|TUR(?:KISH)?|ARA(?:BIC)?|TAM(?:IL)?|TEL(?:UGU)?|CES|CZECH|CZE|DAN(?:ISH)?|FIN(?:NISH)?|HEB(?:REW)?|HUN(?:GARIAN)?|NLD|DUTCH|DUT|NOR(?:WEGIAN)?|POL(?:ISH)?|RON|ROM|ROMANIAN|SWE(?:DISH)?|THA|THAI|UKR(?:AINIAN)?|VIE(?:TNAMESE)?|MULTI|DUAL)\b"#, "i")
    private static let flagPair = JSRegex(#"[\#u{1F1E6}-\#u{1F1FF}][\#u{1F1E6}-\#u{1F1FF}]"#, "u")
    private static let isoPair = JSRegex(
        #"(?:^|[\.\-_\s\[(])(EN|FR|ES|IT|DE|PT|RU|JA|JP|KO|KR|ZH|CN|HI|AR|TR|NL|PL|RO|SV|SE|DA|FI|CS|CZ|HU|TH|UK|UA|VI|GB|US|MX|BR|CA|AU|NZ|TW|HK|IL|HE|SA|AE|EG|GR|ID|MY|PH|IR|FA)(?:[\.\-_\s\])]|$)"#)

    static func parse(_ text: JSHaystack) -> [String] {
        var out: [String] = []
        func add(_ l: String) { if !out.contains(l) { out.append(l) } }
        for m in languageWords.allMatches(text) {
            let upper = text.string(m.range()!).uppercased()
            if let mapped = tokens[upper] {
                add(mapped)
            } else if upper == "MULTI" || upper == "DUAL" {
                add("Multi")
            }
        }
        for m in flagPair.allMatches(text) {
            let r = m.range()!
            let u = text.units
            let a = 0x10000 + ((UInt32(u[r.lowerBound]) - 0xD800) << 10) + (UInt32(u[r.lowerBound + 1]) - 0xDC00)
            let b = 0x10000 + ((UInt32(u[r.lowerBound + 2]) - 0xD800) << 10) + (UInt32(u[r.lowerBound + 3]) - 0xDC00)
            let code = String(UnicodeScalar(UInt8(a - 0x1F1E6 + 65))) + String(UnicodeScalar(UInt8(b - 0x1F1E6 + 65)))
            if let lang = flagLanguages[code] { add(lang) }
        }
        for m in isoPair.allMatches(text) {
            let code = text.string(m.range(1)!).uppercased()
            if let lang = pairLanguages[code] { add(lang) }
        }
        let concrete = out.filter { $0 != "Multi" }
        if concrete.count > 1 { return ["Multi"] + concrete }
        if concrete.count == 1 { return concrete }
        return out.contains("Multi") ? ["Multi"] : []
    }
}
