import Foundation

/// Whether a subtitle could be this film's at all, by its length and its language (classifyContent in
/// autosync/metadata-priors.ts, with the facts the released app gives it: none from outside).
struct SyncContent: Equatable {
    var against = 0.0
    var impossible = false
    var reasons: [String] = []

    var signal: SyncSignal { SyncSignal(.details, raw: 0.5, cleared: false, against: against) }
    var refusal: String { "wrong content: \(reasons.first ?? "metadata hard refuse")" }

    init(_ cues: [SubCue], duration: Double, langs: [String]) {
        let from = cues.map(\.start).filter(\.isFinite).min() ?? 0, to = cues.map(\.end).filter(\.isFinite).max() ?? 0
        let span = max(0, to - from)
        if span > 0, duration > 0 {
            let r = span / duration
            if r > 1.15 {
                against = min(0.95, 0.6 + (r - 1.15))
                impossible = r > 1.35
                reasons.append("sub span \(JS.toFixed(span, 0))s exceeds video \(JS.toFixed(duration, 0))s")
            } else if r < 0.55, cues.count >= 6 {
                let part = abs(r - 0.5) < 0.08 || abs(r - 1 / 3) < 0.08
                against = max(against, part ? 0.55 : 0.3 * (0.55 - r) * 4)
                reasons.append(part ? "sub spans a fraction of the video (split-episode pattern)" : "sub covers little of the video")
            }
        }
        if duration > 0, to > duration + 30 {
            against = max(against, 0.85)
            impossible = impossible || to > duration * 1.25
            reasons.append("last cue \(JS.toFixed(to, 0))s past video end \(JS.toFixed(duration, 0))s")
        }
        let want = langs.map { JS.lowercased($0.take(2)) }
        if !want.isEmpty, let g = Self.language(Self.sample(cues)), !want.contains(g.lang), g.sure >= 0.6 {
            against = max(against, 0.45)
            reasons.append("text looks \(g.lang), requested \(want.joined(separator: "/"))")
        }
        against = min(1, against)
    }

    private static let tags = JSRegex(#"<[^>]*>"#), word = JSRegex(#"[a-zà-ÿ]{2,}"#)
    static func sample(_ cues: [SubCue]) -> String { tags.replacingAll(in: cues.map(\.text).joined(separator: " "), with: " ").take(4000) }

    private static let common: [(String, [String])] = [
        ("en", ["the", "and", "you", "that", "with", "this", "have", "what"]), ("es", ["que", "los", "una", "por", "con", "para", "esta", "como"]),
        ("fr", ["les", "vous", "est", "pas", "une", "des", "que", "pour"]), ("de", ["und", "die", "der", "das", "ist", "nicht", "sie", "ein"]),
        ("it", ["che", "non", "per", "una", "sono", "come", "questo", "delle"]), ("pt", ["que", "nao", "uma", "voce", "com", "para", "isso", "esta"]),
    ]

    /// The language a text in Latin letters is in, by the small words it uses.
    static func language(_ sample: String) -> (lang: String, sure: Double)? {
        let text = JS.trim(sample)
        guard text.length >= 40, !isOtherScript(text) else { return nil }
        let h = JSHaystack(JS.lowercased(text)), words = word.allMatches(h).map { h.string($0.start..<$0.end) }
        guard words.count >= 20 else { return nil }
        let set = Set(words)
        let ranked = common.map { ($0.0, Double($0.1.count(where: set.contains))) }.stableSorted { $1.1 - $0.1 }
        guard ranked[0].1 >= 3 else { return nil }
        return (ranked[0].0, min(1, 0.4 + (ranked[0].1 - ranked[1].1) * 0.15))
    }

    private static func isOtherScript(_ text: String) -> Bool {
        var latin = 0, others = [Int](repeating: 0, count: 6)
        for u in text.utf16 {
            switch u {
            case 0x41...0x5A, 0x61...0x7A, 0xC0...0x24F: latin += 1
            case 0x3040...0x30FF, 0x3400...0x9FFF: others[0] += 1
            case 0x400...0x4FF: others[1] += 1
            case 0x600...0x6FF: others[2] += 1
            case 0xAC00...0xD7AF: others[3] += 1
            case 0x370...0x3FF: others[4] += 1
            case 0x590...0x5FF: others[5] += 1
            default: break
            }
        }
        let most = others.max()!
        return most > latin && Double(most) / Double(latin + others.reduce(0, +)) >= 0.4
    }
}
