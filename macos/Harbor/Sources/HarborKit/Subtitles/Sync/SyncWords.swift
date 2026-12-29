import Foundation

/// Lines of dialogue brought to a form that can be compared (normalizeLine in autosync/consensus.ts,
/// arabic-normalize.ts and dialogue-matches.ts).
enum SyncWords {
    private static let tags = JSRegex(#"<[^>]+>|\{[^}]*\}"#), aside = JSRegex(#"\[[^\]]*\]|\([^)]*\)"#)
    private static let speaker = JSRegex(#"^[\p{Lu}0-9][\p{Lu}0-9 .,'#/-]{0,28}:\s"#, "u"), address = JSRegex(#"https?:\/\/\S+|www\.\S+"#)
    private static let dash = JSRegex(#"^\s*[-–—>]+\s*"#), marks = JSRegex(#"[^\p{L}\p{N}\s]"#, "u"), spaces = JSRegex(#"\s+"#)
    private static let leading = JSRegex(#"^\s+"#)

    static func line(_ raw: String, _ lang: String?) -> String {
        var s = raw.replacingOccurrences(of: "\r", with: " ", options: .literal)
        for r in [tags, aside, address] { s = r.replacingAll(in: s, with: " ") }
        for r in [leading, dash, speaker] { s = r.replacingFirst(in: s, with: "") }
        if SubLang.normalize(lang) == "ar" { return arabic(s) }
        return JS.trim(spaces.replacingAll(in: marks.replacingAll(in: JS.lowercased(s), with: " "), with: " "))
    }

    private static let harakat = JSRegex(#"[\u0610-\u061A\u064B-\u065F\u0670\u06D6-\u06ED]"#, "u")
    private static let invisible = JSRegex(#"[\u061C\u200B-\u200F\u202A-\u202E\u2066-\u2069\uFEFF]"#, "u")
    private static let symbols = JSRegex(#"[\p{P}\p{S}]+"#, "u")

    /// Arabic without its vowel marks, its letters' variants and its own digits, only ever for comparing.
    static func arabic(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for c in harakat.replacingAll(in: invisible.replacingAll(in: s.precomposedStringWithCompatibilityMapping, with: ""), with: "").unicodeScalars {
            switch c.value {
            case 0x640: continue
            case 0x622, 0x623, 0x625, 0x671, 0x672, 0x673, 0x675: out.append("ا")
            case 0x649, 0x6CC: out.append("ي")
            case 0x6A9: out.append("ك")
            case 0x660...0x669: out.append(Unicode.Scalar(c.value - 0x660 + 48)!)
            case 0x6F0...0x6F9: out.append(Unicode.Scalar(c.value - 0x6F0 + 48)!)
            case 0x60C: out.append(",")
            case 0x61B: out.append(";")
            case 0x61F: out.append("?")
            default: out.append(c)
            }
        }
        return JS.lowercased(JS.trim(spaces.replacingAll(in: symbols.replacingAll(in: String(out), with: " "), with: " ")))
    }

    // MARK: Dialogue

    private static let markup = JSRegex(#"<[^>]*>|\{[^}]*\}"#), entities = JSRegex(#"&(?:nbsp|amp|lt|gt|quot);"#, "i")
    private static let notSpeech = [
        JSRegex(#"^[♪♫\s]+$"#), JSRegex(#"^(?:\[[^\]]+\]|\([^)]*\))$"#),
        JSRegex(#"^(?:(?:written\s+and\s+)?directed|written|produced|edited|music|screenplay|story)\s+by\b"#, "i"),
        JSRegex(#"^(?:line\s+producer|executive\s+producers?|director\s+of\s+photography|production\s+designer|gaffer|editor|costume\s+designer|makeup(?:\s*&\s*hair)?\s+artist)\s*:"#, "i"),
        JSRegex(#"\b(?:subtitles?|captions?|translated|translation|transcribed|synchronized|synchronised|syncronized|synced|corrected|encoded|ripped|resynced)\b.{0,65}\b(?:by|from)\b"#, "i"),
        JSRegex(#"(?:www\.|https?:\/\/|opensubtitles|subscene\.com)"#, "i"),
    ]

    /// Something somebody says, not music, a sound, a credit or an advertisement.
    static func isDialogue(_ raw: String) -> Bool {
        let t = JS.trim(spaces.replacingAll(in: entities.replacingAll(in: markup.replacingAll(in: raw, with: " "), with: " "), with: " "))
        return !t.isEmpty && !notSpeech.contains { $0.test(t) } && line(t, nil).length >= 3
    }

    private static let breaks = JSRegex(#"\n+"#)
    static func dialogue(_ raw: String, _ lang: String?) -> String? {
        guard isDialogue(raw) else { return nil }
        let l = line(breaks.replacingAll(in: raw, with: " "), lang)
        return l.length >= 3 ? l : nil
    }

    // MARK: The same lines in two files

    struct Match: Equatable { var source, target: Double; var region: Int; var grouped: Bool }

    private struct Phrase { var text: String; var start: Double; var parts: Int; var ids: [Int]; var region: Int }

    /// One to three lines that follow each other, timed by the first: two files often split a sentence differently.
    private static func phrases(_ cues: [SubCue], _ lang: String?, _ region: Int) -> [Phrase] {
        let texts = cues.map { dialogue($0.text, lang) }
        func usable(_ i: Int) -> Bool { texts[i] != nil && cues[i].start.isFinite && cues[i].end.isFinite && cues[i].end > cues[i].start }
        var out: [Phrase] = []
        for i in cues.indices where usable(i) {
            var j = i, words: [String] = []
            while j < min(cues.count, i + 3), usable(j) {
                if j > i {
                    let p = cues[j - 1]
                    if cues[j].start < p.start || cues[j].start - p.end > 1.5 || cues[j].end - cues[i].start > 16 { break }
                }
                words.append(texts[j]!)
                j += 1
                let t = words.joined(separator: " ")
                if t.length >= 10 { out.append(Phrase(text: t, start: cues[i].start, parts: words.count, ids: (i..<j).map { region << 32 | $0 }, region: region)) }
            }
        }
        return out
    }

    /// Those that say something once only, in the order they come.
    private static func once(_ all: [Phrase]) -> [Phrase] {
        var count: [String: Int] = [:]
        for p in all { count[p.text, default: 0] += 1 }
        return all.filter { count[$0.text] == 1 }
    }

    /// At most one anchor for each line on either side.
    static func matches(_ cues: [SubCue], _ windows: [[SubCue]], _ lang: String?) -> [Match] {
        let own = Dictionary(uniqueKeysWithValues: once(phrases(cues, lang, 0)).map { ($0.text, $0) })
        let pairs = once(windows.enumerated().flatMap { phrases($1, lang, $0) }).compactMap { r in own[r.text].map { ($0, r) } }
            // A whole line is stronger evidence than a joined one.
            .stableSorted({ Double($0.0.parts + $0.1.parts) }, { $0.1.start })
        var usedOwn = Set<Int>(), used = Set<Int>(), out: [Match] = []
        for (s, r) in pairs where usedOwn.isDisjoint(with: s.ids) && used.isDisjoint(with: r.ids) {
            usedOwn.formUnion(s.ids); used.formUnion(r.ids)
            out.append(Match(source: s.start, target: r.start, region: r.region, grouped: s.parts > 1 || r.parts > 1))
        }
        return out
    }
}
