import Foundation

/// "Dark S02E03 (2017)" as somebody types it to find a title's subtitles (subtitles/title-search.ts).
public struct TitleQuery: Equatable, Sendable {
    public var title: String
    public var year: String?
    public var season, episode: Int?

    public init(_ typed: String) {
        var s = " \(typed) "
        for form in [/(?i)\bS(\d{1,2})\s*[.\s-]?\s*E(\d{1,3})\b/, /(?i)\b(\d{1,2})x(\d{1,3})\b/] {
            guard let m = s.firstMatch(of: form) else { continue }
            season = Int(m.1); episode = Int(m.2)
            s.replaceSubrange(m.range, with: " ")
            break
        }
        // A title that is nothing but a year ("1917") keeps it.
        if let m = s.firstMatch(of: /\(?\b(19\d{2}|20\d{2})\b\)?/), !Self.tidy(s.replacing(m.0, with: " ", maxReplacements: 1)).isEmpty {
            year = String(m.1)
            s.replaceSubrange(m.range, with: " ")
        }
        title = Self.tidy(s)
    }

    private static func tidy(_ s: String) -> String { s.replacing(/[()\[\]{}]/, with: " ").replacing(/\s+/, with: " ").trimmingCharacters(in: .whitespaces) }

    public var canSearch: Bool { title.count >= 2 }

    /// Those that fit what was typed first; `playing` is the title on screen, which wins among equals.
    public func ranked<T>(_ all: [T], playing: String?, _ facts: (T) -> (id: String, name: String, isMovie: Bool, year: String?)) -> [T] {
        let want = title.lowercased()
        func score(_ t: T) -> Int {
            let f = facts(t), name = f.name.lowercased()
            var n = f.id == playing ? 90 : 0
            n += name == want ? 100 : name.hasPrefix(want) ? 50 : name.contains(want) ? 20 : 0
            if season != nil { n += f.isMovie ? 0 : 40 } else if f.isMovie { n += 10 }
            if let year, f.year == year { n += 60 }
            return n
        }
        return all.map { ($0, score($0)) }.enumerated().sorted { $0.element.1 != $1.element.1 ? $0.element.1 > $1.element.1 : $0.offset < $1.offset }.map(\.element.0)
    }
}
