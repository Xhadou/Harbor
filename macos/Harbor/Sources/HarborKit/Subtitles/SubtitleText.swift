import Foundation

/// A subtitle's bytes as text (subtitles/encoding.ts). Many are in the old single-byte encodings of
/// their language and say so nowhere, so the likely ones are tried and the most readable one wins.
public struct SubtitleText: Sendable {
    public var text: String
    public var encoding: String
    public var score: Double
    public var healthy: Bool

    private struct Tried { var text: String; var encoding: String; var score: Double; var replaced: Int; var controls: Int }

    private static let commonWords: Set<String> = [
        "أنا", "أنت", "إلى", "الآن", "التي", "الذي", "السلام", "الله", "في", "كان", "لا", "لكن", "لم", "لن", "ما", "من", "هذا", "هذه",
        "هو", "هي", "وهو", "يا", "سلام", "عالم", "العالم", "بالعالم", "مرحبا",
    ]
    private static let sequences = [
        "ال", "لا", "بال", "وال", "لل", "من", "في", "على", "إلى", "أن", "إن", "ما", "هو", "هي", "هذا", "هذه", "كان", "مر", "رح", "حب",
        "عا", "عال", "الم",
    ].map { JSRegex($0) }

    private static func label(_ raw: String) -> String {
        let n = JS.lowercased(JS.trim(raw)).replacingOccurrences(of: "_", with: "-")
        switch n {
        case "utf8": return "utf-8"
        case "utf16le", "utf-16": return "utf-16le"
        case "utf16be": return "utf-16be"
        case "cp1256", "windows1256": return "windows-1256"
        case "cp1252", "windows1252": return "windows-1252"
        case "iso8859-6", "iso-8859-6-i": return "iso-8859-6"
        default: return n
        }
    }

    static func isArabic(_ lang: String?) -> Bool {
        let n = JS.lowercased(JS.trim(lang ?? "")).replacingOccurrences(of: "_", with: "-")
        return ["ar", "ara", "arabic"].contains(n) || n.hasPrefix("ar-")
    }

    private static let marks = JSRegex("[\\u0610-\\u061a\\u0640\\u064b-\\u065f\\u0670\\u06d6-\\u06ed]", "u")
    private static let arabicWord = JSRegex(#"\p{Script=Arabic}{2,}"#, "u")
    private static let mojibake = JSRegex(#"(?:Ã.|Â.|â.|Ø.|Ù.)"#, "u")
    private static let srtTime = JSRegex(#"\d{1,2}:\d{2}:\d{2}[,.]\d{1,3}\s*-->"#)
    private static let assTime = JSRegex(#"^Dialogue:[^\n]*,\d+:\d{2}:\d{2}\.\d{1,3},"#, "im")

    private static func arabicSense(_ text: String) -> Double {
        let h = JSHaystack(marks.replacingAll(in: text.precomposedStringWithCompatibilityMapping, with: ""))
        let words = arabicWord.allMatches(h).map { h.string($0.start..<$0.end) }
        guard !words.isEmpty else { return 0 }
        let common = Double(words.count { commonWords.contains($0) }) / Double(words.count)
        let joined = JSHaystack(words.joined(separator: " "))
        let hits = sequences.reduce(0) { $0 + $1.allMatches(joined).count }
        return common * 0.7 + min(1, Double(hits) / max(2, Double(joined.count) / 3)) * 0.3
    }

    private static func isControl(_ c: UInt32) -> Bool {
        if c == 10 || c == 13 || c == 9 { return false }
        return c < 0x20 || (0x7F...0x9F).contains(c)
    }

    private static func assess(_ text: String, _ encoding: String, declared: String?, lang: String?, validUTF8: Bool) -> Tried {
        var count = 0, content = 0, replaced = 0, controls = 0, badContent = 0, letters = 0, arabic = 0
        for s in text.unicodeScalars {
            count += 1
            let space = s.value < 0x10000 && JS.isWhiteSpace(UInt16(s.value))
            let control = isControl(s.value)
            if !space { content += 1 }
            if s.value == 0xFFFD { replaced += 1 }
            if control { controls += 1 }
            if !space, control || s.value == 0xFFFD { badContent += 1 }
            if s.value < 0x80 ? (s.value | 0x20 >= 0x61 && s.value | 0x20 <= 0x7A) : JSUnicodeTables.letter.contains(s.value) { letters += 1 }
            if s.value >= 0x600, JSUnicodeTables.arabic.contains(s.value) { arabic += 1 }
        }
        let h = JSHaystack(text)
        let per = Double(max(1, content))
        let broken = mojibake.allMatches(h).count
        let printable = Double(content - badContent) / per
        let share = Double(arabic) / Double(max(1, letters))
        let arabicWanted = isArabic(lang), said = !JS.trim(lang ?? "").isEmpty
        var score = 0.16 + printable * 0.64
        if replaced > 0 { score -= 0.32 + min(0.4, Double(replaced) / per) }
        score -= min(0.5, Double(controls) / Double(max(1, count)) * 6)
        score -= min(0.35, Double(broken) / per * 8)
        if srtTime.test(h) || assTime.test(h) { score += 0.06 }
        if !said, share >= 0.25 { score += 0.03 }
        if said, !arabicWanted, share >= 0.25 { score -= 0.08 }
        if declared == encoding { score += 0.07 }
        if encoding == "utf-8", validUTF8 { score += 0.08 }
        if arabicWanted {
            if share >= 0.25 { score += 0.05 } else if letters >= 8 { score -= 0.18 }
            if letters >= 8 { score -= (1 - share) * 0.08 }
            score += arabicSense(text) * 0.08
        }
        return Tried(text: text, encoding: encoding, score: min(1, max(0, score)), replaced: replaced, controls: controls)
    }

    /// Persian and Urdu letters of windows-1256 that macOS has no table entry for.
    private static let farsi: [Int: String] = [0x8A: "ٹ", 0x8F: "ڈ", 0x98: "ک", 0x9A: "ڑ", 0x9F: "ں", 0xAA: "ھ", 0xC0: "ہ", 0xFF: "ے"]

    /// The bytes in one encoding, with U+FFFD where it has no such byte; nil for an encoding this Mac doesn't know.
    private static func decode(_ bytes: Data, _ encoding: String) -> String? {
        switch encoding {
        case "utf-8": return String(decoding: bytes, as: UTF8.self)
        case "utf-16le", "utf-16be":
            let big = encoding == "utf-16be"
            var units: [UInt16] = []
            units.reserveCapacity(bytes.count / 2 + 1)
            var i = bytes.startIndex
            while i + 1 < bytes.endIndex {
                let a = UInt16(bytes[i]), b = UInt16(bytes[i + 1])
                units.append(big ? a << 8 | b : b << 8 | a)
                i += 2
            }
            if i < bytes.endIndex { units.append(0xFFFD) }
            return String(decoding: units, as: UTF16.self)
        default:
            let cf = CFStringConvertIANACharSetNameToEncoding(encoding as CFString)
            guard cf != kCFStringEncodingInvalidId else { return nil }
            let e = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
            if let s = String(data: bytes, encoding: e), !s.isEmpty || bytes.isEmpty { return s }
            // One byte at a time, as only single-byte encodings get this far with holes in them.
            let table = (0...255).map { b -> String in
                let c = String(data: Data([UInt8(b)]), encoding: e)
                if let c, !c.isEmpty { return c }
                if encoding == "windows-1252" { return String(UnicodeScalar(UInt8(b))) }
                return encoding == "windows-1256" ? farsi[b] ?? "\u{FFFD}" : "\u{FFFD}"
            }
            return bytes.reduce(into: "") { $0 += table[Int($1)] }
        }
    }

    public init(_ bytes: Data, declared: String? = nil, lang: String? = nil) {
        let head = Array(bytes.prefix(3))
        let bom: (String, Int)? = head.starts(with: [0xFF, 0xFE]) ? ("utf-16le", 2) : head.starts(with: [0xFE, 0xFF]) ? ("utf-16be", 2)
            : head.starts(with: [0xEF, 0xBB, 0xBF]) ? ("utf-8", 3) : nil
        let body = bytes.dropFirst(bom?.1 ?? 0)
        let valid = (bom == nil || bom!.0 == "utf-8") && String(validating: body, as: UTF8.self) != nil
        let asked = declared.flatMap { $0.isEmpty ? nil : Self.label($0) }
        var tried: [Tried] = []
        func attempt(_ e: String) {
            if let t = Self.decode(body, e) { tried.append(Self.assess(t, e, declared: asked, lang: lang, validUTF8: valid)) }
        }
        var best: Tried?
        if let bom {
            attempt(bom.0)
            best = tried.first
        } else if valid {
            attempt("utf-8")
            best = tried.first
        } else {
            let old = Self.isArabic(lang) ? ["windows-1256", "iso-8859-6", "windows-1252"] : ["windows-1252", "windows-1256", "iso-8859-6"]
            var seen = Set<String>()
            for e in [asked, "utf-8"].compactMap({ $0 }) + old where seen.insert(e).inserted { attempt(e) }
            for t in tried where best == nil || t.score > best!.score { best = t }
        }
        let pick = best ?? Self.assess("", "utf-8", declared: asked, lang: lang, validUTF8: false)
        // Arabic's two old encodings can both read well and mean different letters.
        var unsure = false
        if bom == nil, asked == nil, Self.isArabic(lang), !valid,
           let w = tried.first(where: { $0.encoding == "windows-1256" }), let i = tried.first(where: { $0.encoding == "iso-8859-6" }) {
            unsure = w.text != i.text && abs(w.score - i.score) < 0.012
        }
        text = pick.text
        encoding = pick.encoding
        score = pick.score
        healthy = !unsure && pick.score >= 0.72 && pick.replaced == 0 && pick.controls == 0
    }
}
