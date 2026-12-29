import Foundation

/// The languages of online subtitles, as the released app reads them (subtitles/language.ts). `langKey`
/// names tracks for the menus; these codes are what the providers are asked with and what their
/// answers are matched by, so both apps ask for and rank the same.
public enum SubLang {
    private static let threeToTwo: [String: String] = Dictionary(uniqueKeysWithValues: """
        engen frefr frafr gerde deude spaes itait jpnja korko rusru porpt chizh zhozh araar hinhi thath vievi turtr polpl dutnl nldnl \
        swesv norno danda finfi hebhe indid cescs czecs ellel greel hunhu rumro ronro ukruk tamta telte malml kankn benbn marmr gujgu \
        panpa urdur orior oryor asmas nepne sinsi msams mayms filtl tgltl myamy burmy khmkm laolo fasfa perfa pusps kurku azeaz katka \
        geoka hyehy armhy kazkk uzbuz bulbg srpsr hrvhr bosbs slksk slosk slvsl litlt lavlv estet islis iceis glega catca euseu baqeu \
        glggl cymcy welcy mltmt sqisq albsq mkdmk macmk belbe swasw amham afraf hauha yoryo iboig zulzu 
        """.split(separator: " ").map { (String($0.prefix(3)), String($0.dropFirst(3))) })

    private static let table: [(code: String, name: String)] = """
        en:English|es:Spanish|es-419:Spanish (Latin America)|fr:French|de:German|it:Italian|ja:Japanese|ko:Korean|zh:Chinese|ru:Russian|\
        pt:Portuguese|pt-br:Portuguese (Brazil)|ar:Arabic|hi:Hindi|th:Thai|vi:Vietnamese|tr:Turkish|pl:Polish|nl:Dutch|sv:Swedish|\
        no:Norwegian|da:Danish|fi:Finnish|he:Hebrew|id:Indonesian|cs:Czech|el:Greek|hu:Hungarian|ro:Romanian|uk:Ukrainian|ta:Tamil|\
        te:Telugu|ml:Malayalam|kn:Kannada|bn:Bengali|mr:Marathi|gu:Gujarati|pa:Punjabi|ur:Urdu|or:Odia|as:Assamese|ne:Nepali|si:Sinhala|\
        ms:Malay|tl:Filipino|my:Burmese|km:Khmer|lo:Lao|fa:Persian|ps:Pashto|ku:Kurdish|az:Azerbaijani|ka:Georgian|hy:Armenian|kk:Kazakh|\
        uz:Uzbek|bg:Bulgarian|sr:Serbian|hr:Croatian|bs:Bosnian|sk:Slovak|sl:Slovenian|lt:Lithuanian|lv:Latvian|et:Estonian|is:Icelandic|\
        ga:Irish|ca:Catalan|eu:Basque|gl:Galician|cy:Welsh|mt:Maltese|sq:Albanian|mk:Macedonian|be:Belarusian|sw:Swahili|am:Amharic|\
        af:Afrikaans|ha:Hausa|yo:Yoruba|ig:Igbo|zu:Zulu|
        """.split(separator: "|").compactMap { p in
            let t = p.trimmingCharacters(in: .whitespaces).split(separator: ":", maxSplits: 1)
            return t.count == 2 ? (String(t[0]), String(t[1])) : nil
        }
    private static let names = Dictionary(uniqueKeysWithValues: table.map { ($0.code, $0.name) })

    private static let latin: Set<String> = [
        "es-419", "es-la", "lat", "latam", "latino", "latin american spanish", "spanish (latin america)", "spanish latin america",
        "español latino", "espanol latino", "español latinoamericano",
    ]
    private static let latinRegions = Set("mx ar co cl pe ve ec gt cu bo do hn py sv ni cr pa uy pr 419".split(separator: " ").map(String.init))
    private static let brazil: Set<String> = [
        "pt-br", "pt_br", "pob", "por-br", "brazilian", "brazilian portuguese", "portuguese (brazil)", "portuguese brazil",
        "português (brasil)", "portugues (brasil)", "português brasil", "portugues brasil",
    ]
    /// People search for their own language in their own script before they try English.
    private static let natives: [(String, String)] = [
        ("русский", "ru"), ("español", "es"), ("castellano", "es"), ("français", "fr"), ("deutsch", "de"), ("português", "pt"),
        ("italiano", "it"), ("türkçe", "tr"), ("polski", "pl"), ("日本語", "ja"), ("한국어", "ko"), ("中文", "zh"), ("हिन्दी", "hi"),
        ("bahasa", "id"), ("tiếng việt", "vi"), ("עברית", "he"), ("فارسی", "fa"), ("українська", "uk"), ("nederlands", "nl"), ("svenska", "sv"),
    ]
    private static let byName: [String: String] = {
        var m: [String: String] = [:]
        for (code, name) in table { m[name.lowercased()] = code }
        for (k, v) in [("jp", "ja"), ("mandarin", "zh"), ("cantonese", "zh"), ("العربية", "ar"), ("عربي", "ar")] { m[k] = v }
        for (native, code) in natives {
            m[native] = code
            // The plain letters too, for a keyboard without the accents.
            m[native.decomposedStringWithCanonicalMapping.replacing(/(\p{Script=Latin})\p{M}+/.matchingSemantics(.unicodeScalar)) { $0.output.1 }] = code
        }
        return m
    }()

    public static func normalize(_ input: String?) -> String {
        guard let input, !input.isEmpty else { return "" }
        let raw = JS.lowercased(JS.trim(input))
        if raw == "in" { return "id" }
        if latin.contains(raw) { return "es-419" }
        if brazil.contains(raw) { return "pt-br" }
        let u = Array(raw.utf8)
        if u.count == 2, u.allSatisfy({ $0 >= 0x61 && $0 <= 0x7A }) { return raw }
        if raw.length == 3, let two = threeToTwo[raw] { return two }
        if let c = byName[raw] { return c }
        if raw.contains("-") || raw.contains("_") {
            let parts = raw.split(omittingEmptySubsequences: false) { $0 == "-" || $0 == "_" }.map(String.init)
            let head = parts[0], region = parts[1]
            let code = head.length == 2 ? head : threeToTwo[head] ?? byName[head]
            if code == "es", latinRegions.contains(region) { return "es-419" }
            if code == "pt", region == "br" { return "pt-br" }
            if let code { return code }
        }
        return raw
    }

    public static func name(_ code: String) -> String { names[normalize(code)] ?? code.uppercased() }
    public static func isKnown(_ code: String?) -> Bool { code.map { names[normalize($0)] != nil } ?? false }

    static func base(_ code: String) -> String { code.substringBefore("-") }

    private static let offer = JSRegex(#"^make\s+[\p{L}\p{N}][\p{L}\p{N}\s().,'&+/-]*$"#, "iu")
    /// An add-on that translates on demand lists its offer ("Make Hindi") where a language goes.
    public static func isOffer(_ raw: String?) -> Bool {
        let label = JS.trim(raw ?? "")
        return !label.isEmpty && !isKnown(label) && offer.test(label)
    }

    private static let implausible = JSRegex(#"[=<>{}[\]|\\]|\berror\b|\binvalid\b|\btimed?\s*out\b|\bfailed\b|\brequest\b"#, "i")
    static func isPlausible(_ raw: String?) -> Bool {
        let s = JS.trim(raw ?? "")
        if s.isEmpty || implausible.test(s) { return false }
        return s.length <= 24 || (s.length <= 64 && offer.test(s))
    }

    /// Higher for a language nearer the front of `preferred`; -1 for one that isn't in it.
    public static func score(_ lang: String, _ preferred: [String]) -> Int {
        guard !preferred.isEmpty else { return 0 }
        let n = normalize(lang), all = preferred.map(normalize)
        if let i = all.firstIndex(of: n) { return (all.count - i) * 2 }
        if let i = all.firstIndex(where: { base($0) == base(n) }) { return (all.count - i) * 2 - 1 }
        return -1
    }
}

extension JSRegex {
    /// `text.replace(/…/g, replacement)`.
    func replacingAll(in s: String, with replacement: String) -> String {
        let h = JSHaystack(s)
        let found = allMatches(h)
        guard !found.isEmpty else { return s }
        var out: [UInt16] = [], at = 0
        for m in found { out += h.units[at..<m.start]; out += replacement.utf16; at = m.end }
        return String(decoding: out + h.units[at...], as: UTF16.self)
    }

    /// `text.split(/…/)`, for a pattern without groups that never matches nothing.
    func split(_ s: String) -> [String] {
        let h = JSHaystack(s)
        var out: [String] = [], at = 0
        for m in allMatches(h) { out.append(h.string(at..<m.start)); at = m.end }
        return out + [h.string(at..<h.count)]
    }

    /// The captured groups of the first match, the whole match first.
    func groups(_ s: String) -> [String?]? {
        let h = JSHaystack(s)
        return firstMatch(h).map { m in (0...groupCount).map { m.range($0).map(h.string) } }
    }
}
