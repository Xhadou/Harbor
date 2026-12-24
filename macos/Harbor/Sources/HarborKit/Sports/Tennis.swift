import Foundation

/// The tournaments of both tours, and the draw of one (tennis.ts).
public struct TennisCup: Codable, Hashable, Sendable, Identifiable {
    public var id: String { "\(tour):\(number)" }
    var number: String
    /// "ATP" or "WTA".
    public var tour: String
    public var name: String, venue: String
    /// One of the four Grand Slams.
    public var major: Bool
    public var startMs: Int, endMs: Int
    public var state: SportsGame.State
}

public struct TennisDraw: Codable, Hashable, Sendable {
    public struct Player: Codable, Hashable, Sendable {
        public var name: String
        /// Two of them for a pair from two countries.
        public var flags: [String]
        public var winner: Bool
        public var sets: [String]
    }
    public struct Match: Codable, Hashable, Sendable, Identifiable {
        public var id: String, round: String
        var order: Int
        public var state: SportsGame.State
        public var detail: String
        public var startMs: Int
        public var court: String
        public var players: [Player]
    }
    public struct Round: Codable, Hashable, Sendable { public var name: String; public var matches: [Match] }
    /// "Men's Singles", and its rounds as they are played.
    public struct Section: Codable, Hashable, Sendable { public var name: String; public var rounds: [Round] }
    public struct Champion: Codable, Hashable, Sendable { public var name: String, draw: String, image: String }
    public var cup: TennisCup
    public var sections: [Section]
    public var champions: [Champion]
}

enum TennisPages {
    private static let small = JSRegex("challenger|itf|futures|utr|exhibition", "i"), open = JSRegex("^tbd$", "i")
    private static func state(_ status: JSON?) -> SportsGame.State {
        switch status?["type"]?["state"]?.string { case "in": .live; case "post": .post; default: .pre }
    }
    private static func at(_ v: JSON?) -> Int { v?.string.flatMap { JS.parseDate($0, timeZone: .gmt) }.map { Int($0) } ?? 0 }

    static func cup(_ e: JSON, _ tour: String) -> TennisCup? {
        let name = JS.trim(e["name"]?.text ?? e["shortName"]?.text ?? ""), id = e["id"]?.text ?? ""
        guard !name.isEmpty, !id.isEmpty, !small.test(name) else { return nil }
        return TennisCup(number: id, tour: tour, name: name, venue: e["venue"]?["displayName"]?.text ?? "", major: e["major"]?.bool == true, startMs: at(e["date"]), endMs: at(e["endDate"]), state: state(e["status"]))
    }

    /// What is on first, then what comes, then what is over; each once.
    static func sorted(_ all: [TennisCup]) -> [TennisCup] {
        func rank(_ c: TennisCup) -> Int { switch c.state { case .live: 0; case .pre: 1; default: 2 } }
        var seen = Set<String>()
        return all.filter { seen.insert($0.id).inserted }.sorted { (rank($0), $0.startMs, $0.name) < (rank($1), $1.startMs, $1.name) }
    }

    private static func match(_ c: JSON) -> TennisDraw.Match? {
        func seat(_ s: JSON) -> Double { s["order"]?.double ?? 99 }
        let sides: [JSON] = (c["competitors"]?.array ?? []).enumerated().sorted { a, b in (seat(a.element), a.offset) < (seat(b.element), b.offset) }.map(\.element)
        guard sides.count > 1 else { return nil }
        let players = sides.map { s -> TennisDraw.Player in
            let a = s["athlete"], r = s["roster"]
            func flag(_ p: JSON?) -> String? { p?["flag"]?["href"]?.string?.nilIfEmpty }
            let pair = (r?["athletes"]?.array ?? []).compactMap { flag($0["athlete"] ?? $0) }
            let name = (a?["displayName"]?.text ?? a?["shortName"]?.text)?.nilIfEmpty ?? JS.trim(r?["displayName"]?.text ?? r?["shortDisplayName"]?.text ?? "")
            let sets: [String] = (s["linescores"]?.array ?? []).compactMap { l -> String? in
                if let n = l["value"]?.double { return JS.string(n) }
                return l["displayValue"]?.text?.nilIfEmpty
            }
            return TennisDraw.Player(name: name, flags: flag(a).map { [$0] } ?? pair, winner: s["winner"]?.bool == true, sets: sets)
        }
        guard !players.contains(where: { $0.name.isEmpty || open.test($0.name) }) else { return nil }
        let t = c["status"]?["type"]
        let round = c["round"], order = round?["id"]?.text.flatMap { Int($0) } ?? 0
        return TennisDraw.Match(id: c["id"]?.text ?? "", round: round?["displayName"]?.text ?? "", order: order, state: state(c["status"]),
                     detail: t?["shortDetail"]?.text ?? t?["detail"]?.text ?? "", startMs: at(c["date"]), court: c["court"]?["displayName"]?.text ?? "", players: players)
    }

    static func draw(_ e: JSON, _ cup: TennisCup) -> TennisDraw {
        var order: [String] = [], by: [String: [(name: String, matches: [TennisDraw.Match])]] = [:]
        for g in e["groupings"]?.array ?? [] {
            let part = g["grouping"]?["displayName"]?.text?.nilIfEmpty ?? "Matches"
            if by[part] == nil { by[part] = []; order.append(part) }
            for m in (g["competitions"]?.array ?? []).compactMap(match) {
                let round = m.round.nilIfEmpty ?? part
                if let i = by[part]!.firstIndex(where: { $0.name == round }) { by[part]![i].matches.append(m) } else { by[part]!.append((round, [m])) }
            }
        }
        func first(_ m: [TennisDraw.Match]) -> Int { m.map(\.startMs).filter { $0 > 0 }.min() ?? .max }
        func place(_ m: [TennisDraw.Match]) -> Int { m.map(\.order).filter { $0 > 0 }.min() ?? .max }
        let sections = order.sorted().map { part in
            TennisDraw.Section(name: part, rounds: by[part]!.sorted { (first($0.matches), place($0.matches)) < (first($1.matches), place($1.matches)) }.map { r in .init(name: r.name, matches: r.matches.sorted { $0.startMs < $1.startMs }) })
        }.filter { !$0.rounds.isEmpty }
        var c = cup
        c.state = state(e["status"])
        let champions = (e["previousWinners"]?.array ?? []).map { TennisDraw.Champion(name: $0["displayName"]?.text ?? "", draw: $0["type"]?["text"]?.text ?? "", image: $0["headshot"]?.string ?? "") }.filter { !$0.name.isEmpty }
        return TennisDraw(cup: c, sections: sections, champions: champions)
    }
}

public struct TennisCups: Sendable {
    private let feed: SportsFeed
    public init(_ feed: SportsFeed) { self.feed = feed }

    private func board(_ tour: String, _ dates: String?) async -> [JSON]? {
        await feed.http.jsonOrNil("\(SportsFeed.site)/tennis/\(tour.lowercased())/scoreboard\(dates.map { "?dates=\($0)" } ?? "")")?["events"]?.array
    }

    /// Those that are on, just over, and to come in the next ten weeks; nil when nobody answered.
    public func all() async -> [TennisCup]? {
        let today = feed.days.today, range = "\(today)-\(SportsDays.adding(70, to: today))"
        let found = await withTaskGroup(of: (Int, [TennisCup]?).self) { g in
            for (i, (tour, dates)) in [("ATP", nil), ("ATP", range), ("WTA", nil), ("WTA", range)].enumerated() { g.addTask { (i, await board(tour, dates).map { $0.compactMap { TennisPages.cup($0, tour) } }) } }
            var out: [(Int, [TennisCup]?)] = []
            for await r in g { out.append(r) }
            return out.sorted { $0.0 < $1.0 }.compactMap(\.1)
        }
        return found.isEmpty ? nil : TennisPages.sorted(found.flatMap { $0 })
    }

    /// nil when it couldn't be asked, or the tournament has none yet.
    public func draw(_ cup: TennisCup) async -> TennisDraw? {
        let from = feed.days.stamp(cup.startMs > 0 ? cup.startMs : feed.days.now()), to = cup.endMs > 0 ? feed.days.stamp(cup.endMs) : SportsDays.adding(14, to: from)
        return await board(cup.tour, "\(from)-\(to)")?.first { $0["id"]?.text == cup.number }.map { TennisPages.draw($0, cup) }
    }
}
