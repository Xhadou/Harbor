import Foundation

/// One side of a match, or one entry of a race (lib/sports/espn-types.ts).
public struct SportsSide: Codable, Hashable, Sendable {
    public struct Period: Codable, Hashable, Sendable {
        public var period: Int
        public var value: String
        public var winner: Bool?
        public var tiebreak: String?
    }
    /// A person of a doubles pair or a relay, which the source gives as one entry.
    public struct Member: Codable, Hashable, Sendable {
        public var id: String, name: String, flag: String
    }

    public var id = ""
    public var name = ""
    public var abbr = ""
    public var logo = ""
    public var score = ""
    public var winner = false
    public var periods: [Period]?
    public var currentPoint: String?
    public var serving: Bool?
    public var record: String?
    public var rank: Int?
    public var athleteId: String?
    public var athleteSource: String?
    public var athleteImage: String?
    public var members: [Member]?

    public init(id: String = "", name: String = "", abbr: String = "", logo: String = "", score: String = "", winner: Bool = false) {
        self.id = id; self.name = name; self.abbr = abbr; self.logo = logo; self.score = score; self.winner = winner
    }
}

public struct SportsContext: Codable, Hashable, Sendable {
    public var id = ""
    public var name = ""
    public var round = ""
    public var draw = ""
    public var venue = ""
    public var major = false
    public var court: String?
    public var bestOf: Int?
}

public struct SportsGame: Codable, Hashable, Sendable, Identifiable {
    public enum State: String, Codable, Sendable { case pre, live = "in", post }

    /// Set only when the game comes from an answer kept from earlier.
    public var savedAt: Int?
    public var eventId: String
    public var league: String
    public var state: State
    public var detail: String
    public var home: SportsSide
    public var away: SportsSide
    /// Everyone in a race or on a leaderboard.
    public var field: [SportsSide]?
    public var startMs: Int
    /// The day alone ("2026-12-26"), where no time has been published; `startMs` then only sorts.
    public var dateOnly: String?
    public var context: SportsContext?
    public var source: String?
    public var artwork: String?
    public var poster: String?
    public var broadcasts: [String]?

    enum CodingKeys: String, CodingKey {
        case savedAt, eventId = "id", league, state, detail, home, away, field, startMs, dateOnly, context, source, artwork, poster, broadcasts
    }

    public init(eventId: String, league: String, state: State, detail: String = "", home: SportsSide = SportsSide(), away: SportsSide = SportsSide(), startMs: Int = 0) {
        self.eventId = eventId; self.league = league; self.state = state; self.detail = detail
        self.home = home; self.away = away; self.startMs = startMs
    }

    /// `gameKey`: the same id can come from two sources.
    public var id: String { "\(source ?? "espn"):\(league):\(eventId)" }
    public var isLive: Bool { state == .live && savedAt == nil }
    public var hasTwoSides: Bool { !home.name.isEmpty && !away.name.isEmpty }
    /// What the event is called: its own name, or the two sides.
    public var title: String {
        if let name = context?.name, !name.isEmpty { return name }
        return [home.name, away.name].filter { !$0.isEmpty }.joined(separator: " vs ")
    }
}

public struct SportsLeague: Codable, Hashable, Sendable, Identifiable {
    public var key: String
    public var label: String
    public var labelEn: String
    public var labelRu: String?
    public var tag: String
    public var path: String
    public var logo: String
    public var group: String
    /// What the mark needs behind it to be seen: "light" or "dark".
    public var canvas: String?
    public var site: String?
    public var id: String { key }
    /// Leagues whose path is a number come from TheSportsDB.
    public var isDb: Bool { !path.isEmpty && path.utf8.allSatisfy { $0 >= 0x30 && $0 <= 0x39 } }
}

public struct SportsGroup: Codable, Hashable, Sendable, Identifiable {
    public var key: String
    public var label: String
    public var labelEn: String
    public var labelRu: String?
    public var id: String { key }
}

/// A group whose events have a whole field in them rather than two sides.
enum SportsKinds {
    static let field: Set<String> = ["motorsport", "golf", "cycling", "swimming", "athletics"]
}

extension Encodable {
    /// The value as the document it is stored as.
    func asJSON() -> JSON {
        let e = JSONEncoder()
        e.outputFormatting = [.withoutEscapingSlashes, .sortedKeys]
        return (try? e.encode(self)).flatMap { try? JSON(parsing: $0) } ?? .null
    }
}

extension JS {
    /// What JavaScript takes for true of a value read from JSON.
    static func truthy(_ v: JSON?) -> Bool {
        guard let v, !v.isNull else { return false }
        return v.bool ?? v.string.map { !$0.isEmpty } ?? v.double.map { $0 != 0 } ?? true
    }
}

extension JSON {
    /// Itself, unless JavaScript's `||` would pass over it.
    var given: JSON? { JS.truthy(self) ? .some(self) : .none }
}
