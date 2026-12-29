import Foundation

/// A review's words as they are shown (critics-pick/linked-review.tsx): its few signs for slanted and
/// bold text read, and the film's people in it known by number.
public struct CriticWords: Hashable, Sendable {
    public struct Part: Hashable, Sendable {
        public var text: String
        public var slanted = false, bold = false
        /// TMDB's number of who is named.
        public var person: Int?
    }

    public private(set) var parts: [Part] = []
    /// Who is named, each time they are.
    public var named: [Int] { parts.compactMap(\.person) }

    public init(_ text: String, people: [CriticFacts.Person]) {
        let (names, rx) = Self.index(people)
        read(text, false, false, names, rx)
    }

    /// Whole names, and last names only one of them has.
    private static func index(_ people: [CriticFacts.Person]) -> ([String: Int], NSRegularExpression?) {
        var out: [String: Int] = [:], last: [String: [Int]] = [:]
        for p in people where !p.name.isEmpty && out[p.name] == nil { out[p.name] = p.id }
        for p in people {
            let w = p.name.split(whereSeparator: \.isWhitespace)
            if w.count > 1, let l = w.last, l.utf16.count >= 3 { last[String(l), default: []].append(p.id) }
        }
        for (l, who) in last where who.count == 1 && out[l] == nil { out[l] = who[0] }
        guard !out.isEmpty else { return ([:], nil) }
        let any = out.keys.sorted { ($0.count, $1) > ($1.count, $0) }.map(NSRegularExpression.escapedPattern).joined(separator: "|")
        return (out, try? NSRegularExpression(pattern: "(?<![\\p{L}\\p{N}_])(?:\(any))(?![\\p{L}\\p{N}_])"))
    }

    private nonisolated(unsafe) static let tag = /^<(em|i|strong|b)>([\s\S]*?)<\/\1>/.ignoresCase()
    private nonisolated(unsafe) static let line = /^<br\s*\/?>/.ignoresCase()

    private mutating func read(_ s: String, _ slanted: Bool, _ bold: Bool, _ names: [String: Int], _ rx: NSRegularExpression?) {
        var plain = "", rest = s[...]
        func flush(_ to: inout CriticWords) { to.add(plain, slanted, bold, names, rx); plain = "" }
        while let c = rest.first {
            if c == "<" {
                if let m = rest.prefixMatch(of: Self.line) { plain += "\n"; rest = rest[m.range.upperBound...]; continue }
                if let m = rest.prefixMatch(of: Self.tag) {
                    flush(&self)
                    let strong = ["b", "strong"].contains(m.1.lowercased())
                    read(String(m.2), slanted || !strong, bold || strong, names, rx)
                    rest = rest[m.range.upperBound...]
                    continue
                }
            }
            if rest.hasPrefix("**"), let end = rest.dropFirst(2).range(of: "**"), end.lowerBound > rest.index(rest.startIndex, offsetBy: 2) {
                flush(&self)
                read(String(rest.dropFirst(2)[..<end.lowerBound]), slanted, true, names, rx)
                rest = rest[end.upperBound...]
                continue
            }
            if c == "*" || c == "_" {
                let inner = rest.dropFirst()
                if let end = inner.firstIndex(of: c), end > inner.startIndex {
                    let before = rest.startIndex == s.startIndex ? " " : s[s.index(before: rest.startIndex)], after = inner.index(after: end) < s.endIndex ? s[inner.index(after: end)] : " "
                    let opens = c == "*" ? !inner.first!.isWhitespace : Self.stands(before) && Self.stands(after)
                    if opens {
                        flush(&self)
                        read(String(inner[..<end]), true, bold, names, rx)
                        rest = rest[inner.index(after: end)...]
                        continue
                    }
                }
            }
            plain.append(c)
            rest = rest.dropFirst()
        }
        flush(&self)
    }

    /// An underscore inside a word is part of it.
    private static func stands(_ c: Character) -> Bool { c.isWhitespace || ".,!?;:\"')([]".contains(c) }

    private mutating func add(_ s: String, _ slanted: Bool, _ bold: Bool, _ names: [String: Int], _ rx: NSRegularExpression?) {
        guard !s.isEmpty else { return }
        var text = s
        for (sign, c) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&nbsp;", " "), ("&amp;", "&")] { text = text.replacingOccurrences(of: sign, with: c) }
        func put(_ t: String, _ who: Int? = nil) {
            guard !t.isEmpty else { return }
            if who == nil, let l = parts.last, l.person == nil, l.slanted == slanted, l.bold == bold { parts[parts.count - 1].text += t } else { parts.append(Part(text: t, slanted: slanted, bold: bold, person: who)) }
        }
        guard let rx else { return put(text) }
        // What stands in quotes is what somebody says in the film: no names are looked for there.
        let whole = text as NSString
        let quotes = (try? NSRegularExpression(pattern: "\"[^\"]*\"|“[^”]*”"))?.matches(in: text, range: NSRange(location: 0, length: whole.length)).map(\.range) ?? []
        var at = 0
        for hit in rx.matches(in: text, range: NSRange(location: 0, length: whole.length)).map(\.range) where !quotes.contains(where: { NSIntersectionRange($0, hit).length > 0 }) {
            put(whole.substring(with: NSRange(location: at, length: hit.location - at)))
            let name = whole.substring(with: hit)
            put(name, names[name])
            at = hit.location + hit.length
        }
        put(whole.substring(from: at))
    }
}

extension PersonPage {
    /// person-hover-card.tsx: "Actor", from TMDB's "Acting".
    public var trade: String? {
        guard let d = department?.nilIfBlank else { return nil }
        return switch d.lowercased() {
        case "acting": trKey("Actor")
        case "directing": trKey("Director")
        case "writing": trKey("Writer")
        case "production": trKey("Producer")
        case "sound": trKey("Composer")
        case "camera": trKey("Cinematographer")
        default: d
        }
    }

    /// The three of their titles most people voted on.
    public var bestKnown: [String] {
        var had = Set<String>()
        return Array((cast + crew).filter { !$0.meta.name.isEmpty }.stableSorted { $0.title.votes > $1.title.votes }.map(\.meta.name).filter { had.insert($0).inserted }.prefix(3))
    }

    /// The first sentences about them.
    public var shortBio: String? {
        guard let b = bio?.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression).trimmed, !b.isEmpty else { return nil }
        guard b.count > 240 else { return b }
        let cut = b.prefix(240)
        return (cut.lastIndex(of: " ").map { String(cut[..<$0]) } ?? String(cut)) + "…"
    }
}
