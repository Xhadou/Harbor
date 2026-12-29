import Foundation

/// Settings search (search-match.ts): words in any order, small misspellings, and other words for
/// the same idea, over an index of what the pages say.
public struct SettingsSearch: Sendable {
    public struct Entry: Hashable, Sendable {
        /// What the row is called, already in the app's language.
        public var label: String
        /// The rest it can be found by: its line of explanation, the English words, other names.
        public var words: [String]
        public init(label: String, words: [String] = []) { self.label = label; self.words = words }
    }

    private struct Indexed: Sendable { let hay: String; let tokens: [String] }

    private let entries: [Entry]
    private let indexed: [Indexed]
    private let vocabulary: Set<String>

    public init(_ entries: [Entry]) {
        self.entries = entries
        indexed = entries.map { e in
            let hay = ([e.label] + e.words).map(Self.normalize).joined(separator: "\n")
            return Indexed(hay: hay, tokens: Self.tokens(hay))
        }
        vocabulary = Set(indexed.flatMap(\.tokens))
    }

    /// Indices of the entries that match, best first; entries alike keep their order.
    public func matches(_ query: String) -> [Int] {
        let needle = Self.needle(query)
        guard !needle.isEmpty else { return [] }
        let required = required(needle)
        let hits = indexed.indices.filter { i in
            let e = indexed[i]
            if e.hay.contains(needle) { return true }
            guard !required.isEmpty else { return false }
            let found = required.count { Self.hits($0, e) }
            return found >= required.count - required.count / 4
        }
        return hits.map { ($0, Self.rank(needle, entries[$0])) }
            .sorted { ($0.1, Double($0.0)) < ($1.1, Double($1.0)) }.map(\.0)
    }

    // MARK: Words

    private static let filler: Set<String> = [
        "a", "an", "the", "my", "me", "i", "is", "are", "was", "be", "to", "of", "on", "in", "at", "for", "and", "or", "it", "its", "this",
        "that", "these", "those", "with", "from", "by", "how", "do", "does", "did", "can", "cant", "dont", "doesnt", "wont", "when", "why",
        "what", "where", "which", "who", "not", "no", "so", "too", "very", "just", "get", "got", "keep", "turn", "want", "wants", "need",
        "needs", "please", "make", "makes", "off",
    ]

    static func normalize(_ s: String) -> String {
        var out = ""
        for u in s.lowercased().decomposedStringWithCanonicalMapping.unicodeScalars {
            switch u.value {
            case 0x300...0x36F: continue
            case 0x27, 0x2018, 0x2019, 0x201A, 0x201B, 0x2032, 0x2035: continue
            case 0x22, 0x201C, 0x201D, 0x201E, 0x201F, 0x2033, 0x2036: out.append(" ")
            default: out.unicodeScalars.append(u)
            }
        }
        return out.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    static func tokens(_ s: String) -> [String] {
        s.unicodeScalars.split { !CharacterSet.alphanumerics.contains($0) }.map(String.init).filter { $0.count > 1 }
    }

    private static func needle(_ query: String) -> String {
        var s = " " + normalize(query) + " "
        for (from, to) in searchPhrases { s = s.replacingOccurrences(of: " \(from) ", with: " \(to) ") }
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static func forms(_ w: String) -> [String] { w.count > 3 && w.hasSuffix("s") ? [w, String(w.dropLast())] : [w] }

    private static let synonyms: [String: [String]] = {
        var out: [String: [String]] = [:]
        for line in searchConcepts {
            for w in line { out[w, default: []] += line.filter { $0 != w && !(out[w] ?? []).contains($0) } }
        }
        return out
    }()

    /// Other words for the same idea; a word on no line is first read as a misspelling of one.
    private static func synonyms(of word: String) -> [String] {
        for f in forms(word) { if let direct = synonyms[f] { return direct } }
        let budget = budget(word)
        guard budget > 0 else { return [] }
        for line in searchConcepts {
            for known in line where distance(word, known, budget) <= budget { return [known] + (synonyms[known] ?? []) }
        }
        return []
    }

    private static func means(_ word: String, _ tokens: [String]) -> Bool {
        let other = synonyms(of: word)
        return !other.isEmpty && tokens.contains { t in forms(t).contains(where: other.contains) }
    }

    private static func hits(_ word: String, _ e: Indexed) -> Bool {
        forms(word).contains(where: e.hay.contains) || fuzzy(word, e.tokens) || means(word, e.tokens)
    }

    private func required(_ needle: String) -> [String] {
        let words = Self.tokens(needle).filter { !Self.forms($0).contains(where: Self.filler.contains) }
        let known = words.filter { w in
            Self.forms(w).contains(where: vocabulary.contains) || Self.fuzzy(w, vocabulary) || Self.synonyms(of: w).contains(where: vocabulary.contains)
        }
        let candidates = known.isEmpty ? words : known
        let specific = candidates.filter { !searchWeakWords.contains($0) }
        return specific.isEmpty ? candidates : specific
    }

    private static func rank(_ needle: String, _ e: Entry) -> Double {
        let name = normalize(e.label)
        let words = e.words.map(normalize)
        let tier: Double = name == needle ? 0 : name.hasPrefix(needle) ? 1 : name.contains(needle) ? 2
            : words.contains(needle) ? 3 : words.contains { $0.hasPrefix(needle) } ? 4 : 5
        let length = Double(name.count) / 500
        if tier < 5 {
            let at = name.range(of: needle).map { Double(name.distance(from: name.startIndex, to: $0.lowerBound)) } ?? 200
            return tier * 1000 + at + length
        }
        let asked = tokens(needle).filter { !forms($0).contains(where: filler.contains) }
        let nameTokens = tokens(name)
        let said = asked.filter { w in forms(w).contains(where: name.contains) || fuzzy(w, nameTokens) }
        let meant = asked.filter { !said.contains($0) && means($0, nameTokens) }
        return 5000 - Double(said.count) * 100 - Double(meant.count) * 60 + length
    }

    // MARK: Misspellings

    private static func budget(_ w: String) -> Int { w.count >= 8 ? 2 : w.count >= 4 ? 1 : 0 }

    private static func fuzzy(_ word: String, _ candidates: some Sequence<String>) -> Bool {
        let max = budget(word)
        return max > 0 && candidates.contains { distance(word, $0, max) <= max }
    }

    /// Edits (and swaps of neighbours) from one word to the other; over `max` it stops counting.
    static func distance(_ a: String, _ b: String, _ max: Int) -> Int {
        let a = Array(a.unicodeScalars), b = Array(b.unicodeScalars)
        if abs(a.count - b.count) > max { return max + 1 }
        if a.isEmpty || b.isEmpty { return Swift.max(a.count, b.count) }
        var before: [Int] = [], last = Array(0...b.count)
        for i in 1...a.count {
            var row = [i]
            for j in 1...b.count {
                var v = min(last[j] + 1, row[j - 1] + 1, last[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1))
                if i > 1, j > 1, a[i - 1] == b[j - 2], a[i - 2] == b[j - 1] { v = min(v, before[j - 2] + 1) }
                row.append(v)
            }
            if row.min()! > max { return max + 1 }
            (before, last) = (last, row)
        }
        return last[b.count]
    }
}
