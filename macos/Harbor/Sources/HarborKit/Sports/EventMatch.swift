import Foundation

/// Whether a channel's or a programme's name is about one event (event-match.ts). A surname counts
/// only together with the opponent's; a city alone never makes a match.
struct EventMatch: Sendable {
    struct Evidence: Hashable, Sendable {
        var both: Bool, numberMatch: Bool, conflict: Bool
        var score: Int { both ? 120 : numberMatch ? 95 : 0 }
    }

    private static let pair = JSRegex(#"\b(?:vs?\.?|versus)\s+"#, "i")
    private static let digits = JSRegex(#"^\d+$"#)
    private static let ufc = JSRegex(#"\bufc\s*(\d{3,4})\b"#, "i")
    private static let date = JSRegex(#"\b(20\d{2})[-/.](\d{2})[-/.](\d{2})\b"#)
    private static let replay = JSRegex(#"\b(?:ended|replay|rerun|highlights|classic)\b"#, "i")
    private static let skipped: Set<String> = ["jr", "sr", "ii", "iii", "vs", "v", "fc", "cf", "sc", "the"]
    private static let common: Set<String> = ["united", "city", "club", "sporting", "athletic", "state", "university"]

    private let sides: [[String]]
    private let titlePair: [String?]
    private let number: String?
    private let day: Int

    private static func normal(_ s: String) -> String { SportsText.plain(JS.lowercased(s)) }
    private static func words(_ s: String) -> [String] { normal(s).split(on: " ").filter { !skipped.contains($0) } }
    private static func capture(_ re: JSRegex, _ s: String, _ group: Int = 1) -> String? {
        let h = JSHaystack(s)
        return re.firstMatch(h)?.range(group).map(h.string)
    }

    init(_ game: SportsGame) {
        let title = game.context?.name ?? ""
        let h = JSHaystack(title)
        var parts: [String] = [], from = 0
        for m in Self.pair.allMatches(h) { parts.append(h.string(from..<m.start)); from = m.end }
        parts.append(h.string(from..<h.units.count))
        titlePair = parts.count == 2
            ? [JS.split(parts[0], ":").last!, parts[1]].map { Self.words($0).filter { !Self.digits.test($0) }.last }
            : []
        sides = [game.home, game.away].map { Self.words($0.name) }
        number = Self.capture(Self.ufc, title)
        day = Int((Double(game.startMs) / 86_400_000).rounded(.down))
    }

    private static func has(_ text: String, _ phrase: String) -> Bool { phrase.length >= 3 && text.contains(" \(phrase) ") }

    func evidence(_ name: String) -> Evidence {
        let channel = " " + Self.normal(name) + " "
        func hit(_ i: Int) -> Bool {
            let words = sides[i]
            if Self.has(channel, words.joined(separator: " ")) { return true }
            guard let last = words.last, !Self.common.contains(last), last != sides[1 - i].last else { return false }
            return Self.has(channel, last)
        }
        let both = (titlePair.count == 2 && titlePair.allSatisfy { $0.map { !$0.isEmpty && Self.has(channel, $0) } ?? false }) || (hit(0) && hit(1))
        let own = Self.capture(Self.ufc, name)
        var other = false
        let h = JSHaystack(name)
        if let m = Self.date.firstMatch(h), let y = Int(h.string(m.range(1)!)), let mo = Int(h.string(m.range(2)!)), let d = Int(h.string(m.range(3)!)) {
            other = abs(ISODate.days(year: y, month: mo, day: d) - day) > 1
        }
        return Evidence(both: both, numberMatch: number != nil && number == own, conflict: (number != nil && own != nil && number != own) || other || Self.replay.test(name))
    }
}
