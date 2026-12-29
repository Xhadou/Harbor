import Foundation

public struct SportsSlice: Codable, Hashable, Sendable {
    public var at: Int
    public var games: [SportsGame]
}

/// What a page shows of the slices it asked for (hub-cache.ts).
public struct SportsSnapshot: Hashable, Sendable {
    public var games: [SportsGame] = []
    /// The oldest answer in it; 0 with none.
    public var at = 0
    public var stale = false
    public var failed: [String] = []
    public var pending = 0
    public init() {}
}

public enum SportsBoard {
    static func freshFor(_ key: String) -> Int { key.hasSuffix("@upcoming") ? 900_000 : 90_000 }

    static func shown(_ slice: SportsSlice, fresh: Bool) -> SportsSlice {
        fresh ? slice : SportsSlice(at: slice.at, games: slice.games.map { var g = $0; g.savedAt = slice.at; return g })
    }

    /// `mergeSlices`: later answers win, and an account's full board for a day replaces the public calendar's.
    static func merge(_ slices: [SportsSlice], _ days: SportsDays) -> [SportsGame] {
        var order: [String] = [], byId: [String: SportsGame] = [:]
        for slice in slices.stableSorted(by: { $0.at < $1.at }) {
            for g in slice.games { if byId.updateValue(g, forKey: g.id) == nil { order.append(g.id) } }
        }
        let all = order.map { byId[$0]! }
        let accounts = Set(all.filter { $0.source == "api-sports" }.map { $0.league + ":" + days.stamp($0.startMs) })
        return all.filter { $0.source != "thesportsdb-hub" || accounts.isEmpty || !accounts.contains($0.league + ":" + days.stamp($0.startMs)) }.stableSorted { $0.startMs < $1.startMs }
    }

    /// Two lists of games as one; what the second says of a game wins.
    public static func merged(_ a: [SportsGame], _ b: [SportsGame], _ days: SportsDays) -> [SportsGame] {
        merge([SportsSlice(at: 1, games: a), SportsSlice(at: 2, games: b)], days)
    }

    /// `eventCards`: one card for an evening or a tournament, its headliner on it.
    public static func cards(_ games: [SportsGame]) -> [SportsGame] {
        var order: [String] = [], kept: [String: (SportsGame, Int)] = [:]
        for g in games {
            let key = (g.context?.id).flatMap(\.nilIfEmpty).map { "\(g.source ?? "espn"):\(g.league):\($0)" } ?? g.id
            let name = JS.lowercased(g.context?.name ?? "")
            let headline = [g.home, g.away].count { side in
                guard let last = JS.split(JS.lowercased(side.name), " ").last, last.length > 2 else { return false }
                return name.contains(last)
            }
            guard let (prior, before) = kept[key] else { order.append(key); kept[key] = (g, headline); continue }
            if headline > before || (headline == before && g.context != nil && g.startMs > prior.startMs) { kept[key] = (g, headline) }
        }
        return order.map { kept[$0]!.0 }.stableSorted { $0.startMs < $1.startMs }
    }

    /// `filterCachedTournament`: a tournament's answer has the earlier rounds in it too.
    static func ofItsDay(_ key: String, _ games: [SportsGame], _ days: SportsDays) -> [SportsGame] {
        let p = JS.split(key, "@")
        guard p.count == 3, p[2] == "day", ["TENNIS", "TENNIS_WTA"].contains(p[0]) else { return games }
        return games.filter { days.isOn($0, p[1]) }
    }

    private static func rank(_ s: SportsGame.State) -> Int { s == .live ? 0 : s == .pre ? 1 : 2 }
    /// `sortGames`: live, then coming, then the latest results.
    public static func sorted(_ games: [SportsGame]) -> [SportsGame] {
        games.stableSorted { a, b in
            if a.state != b.state { return rank(a.state) < rank(b.state) }
            return a.state == .post ? a.startMs > b.startMs : a.startMs < b.startMs
        }
    }

    static func unique(_ games: [SportsGame]) -> [SportsGame] {
        var seen = Set<String>()
        return games.filter { seen.insert($0.id).inserted }
    }
}

/// Which leagues are shown, and what is put first (personalization.ts, hub-discovery.ts, live-schedule.ts, hot-events.ts).
public enum SportsPicks {
    /// Leagues chosen in Settings or by following; an empty choice made on purpose stays empty.
    public static func leagues(_ catalog: [SportsLeague], saved: [String], personalized: Bool, defaults: [String]) -> [String] {
        let known = Set(catalog.map(\.key))
        var seen = Set<String>()
        return (saved.isEmpty && !personalized ? defaults : saved).filter { known.contains($0) && seen.insert($0).inserted }
    }

    public struct Scope: Hashable, Sendable {
        public var group: String
        public var groups: Set<String>
        public var options: [SportsLeague]
        public var league: String
        public var keys: [String]
    }
    /// Looking at a sport from Explore is for now; what is followed stays as it is.
    public static func scope(_ catalog: [SportsLeague], selected: [String], group asked: String, browsing: Bool, league: String) -> Scope {
        let followed = Set(selected)
        let groups = Set(catalog.filter { followed.contains($0.key) }.map(\.group))
        let group = asked == "all" || groups.contains(asked) || browsing ? asked : "all"
        let options = catalog.filter { (browsing && group != "all" ? $0.group == group : followed.contains($0.key)) && (group == "all" || $0.group == group) }
        let one = options.contains { $0.key == league } ? league : ""
        return Scope(group: group, groups: groups, options: options, league: one, keys: one.isEmpty ? options.map(\.key) : [one])
    }

    public static func games(_ games: [SportsGame], of keys: [String], in catalog: [SportsLeague]) -> [SportsGame] {
        let chosen = Set(keys), tags = Set(catalog.filter { chosen.contains($0.key) }.map(\.tag))
        return games.filter { tags.contains($0.league) }
    }

    /// One board for football, every other scoreboard once.
    static func liveKeys(_ leagues: [SportsLeague]) -> [String] {
        var paths = Set<String>()
        return leagues.compactMap { l in
            guard l.group != "esports", l.path.contains("/"), paths.insert(l.group == "soccer" ? "soccer/all" : l.path).inserted else { return nil }
            return l.group == "soccer" ? "SOCCER_ALL" : l.key
        }
    }

    /// `diverseEvents`: a league's full day doesn't bury the others.
    public static func varied(_ games: [SportsGame], _ limit: Int = 18) -> [SportsGame] {
        var seen = Set<String>()
        let first = games.filter { seen.insert($0.league).inserted }
        return Array(SportsBoard.unique(first + games).prefix(limit))
    }

    private static let numbered = JSRegex(#"^UFC \d"#)
    /// What the top of the page turns through.
    public static func featured(live: [SportsGame], upcoming: [SportsGame]) -> [SportsGame] {
        func next(_ tag: String) -> SportsGame? { upcoming.first { $0.league == tag } }
        let ufc = upcoming.first { $0.league == "UFC" && numbered.test($0.context?.name ?? "") }
        let pool = [ufc] + live.prefix(2).map(Optional.some) + [next("BOXING"), next("F1"), next("NBA")] + varied(upcoming, 8).map(Optional.some)
        var seen = Set<String>()
        return Array(pool.compactMap { $0 }.filter { g in seen.insert((g.context?.id).flatMap(\.nilIfEmpty).map { "\(g.league):\($0)" } ?? g.id).inserted }.prefix(8))
    }

    public struct Hot: Hashable, Sendable, Identifiable {
        public var game: SportsGame
        public var reason: String
        public var icon: String
        public var score: Double
        public var group: String
        public var id: String { game.id }
    }
    private static let stage = JSRegex(#"\b(?:grand final|finals|championship|world cup|super bowl)\b|(?:^|\s)final(?:\s|$)"#, "i")
    private static let ufcNumber = JSRegex(#"^UFC\s+\d+\b"#, "i")
    /// `hotEvents`: judged by what the schedule says, never by a made-up audience.
    public static func hot(_ games: [SportsGame], _ days: SportsDays, _ data: SportsData = .current, follows: (SportsGame) -> Bool = { _ in false }) -> [Hot] {
        let now = days.now(), day = 86_400_000
        let t = days.today, today = "\(t.prefix(4))-\(t.dropFirst(4).prefix(2))-\(t.suffix(2))"
        let open = SportsBoard.cards(games.filter { g in
            guard g.state != .post, g.startMs < now + 30 * day else { return false }
            if g.state == .live { return g.savedAt == nil && g.startMs > now - day }
            return g.dateOnly.map { $0 >= today } ?? (g.startMs >= now)
        })
        let rated = open.map { g -> Hot in
            let group = data.league(tag: g.league)?.group ?? "other"
            let title = "\(g.context?.name ?? "") \(g.context?.round ?? "") \(g.detail)"
            var reason = trKey("In the spotlight"), icon = "flame", score = 10.0
            if g.context?.major == true || stage.test(title) { reason = trKey("Championship stage"); icon = "trophy"; score += 55 }
            else if g.league == "UFC", ufcNumber.test(title) { reason = trKey("Numbered UFC event"); icon = "combat"; score += 48 }
            else if g.league == "F1" { reason = trKey("Grand Prix weekend"); icon = "motorsport"; score += 42 }
            else if group == "boxing" || group == "combat" { reason = trKey("Fight night"); icon = "boxing"; score += 30 }
            else if ["UCL", "NFL", "NBA"].contains(g.league) { score += 20 }
            if follows(g) {
                score += 18
                if reason == "In the spotlight" { reason = trKey("Your team"); icon = "crown" }
            }
            if g.state == .live { score += 28; reason = trKey("Live now") }
            score += max(0, 14 - max(0, Double(g.startMs - now) / Double(day)))
            return Hot(game: g, reason: reason, icon: icon, score: score, group: group)
        }.stableSorted { a, b in
            if a.score != b.score { return a.score > b.score }
            if a.game.startMs != b.game.startMs { return a.game.startMs < b.game.startMs }
            return JS.localeBefore(a.game.eventId, b.game.eventId)
        }
        var counts: [String: Int] = [:]
        return Array(rated.filter { counts[$0.group, default: 0] += 1; return counts[$0.group]! <= 6 }.prefix(24))
    }

    private static let plainStage = JSRegex(#"^(?:standard|std|regular season|0|\d{1,2})$"#, "i")
    public struct ContextRow: Hashable, Sendable {
        public enum Kind: String, Sendable { case stage, venue, broadcast, start }
        public var kind: Kind
        public var text: String
        public var ms: Int?
    }
    /// `matchCardContext`: what a card can say from the scoreboard alone.
    public static func context(_ g: SportsGame, now: Int) -> [ContextRow] {
        func text(_ s: String?, _ n: Int = 180) -> String { JS.trim(s ?? "").take(n) }
        func unique(_ a: [String]) -> [String] { var seen = Set<String>(); return a.filter { seen.insert($0).inserted } }
        let stage = unique([text(g.context?.round), text(g.context?.draw)].filter { !$0.isEmpty && !plainStage.test($0) })
        let venue = text(g.context?.venue)
        let channels = unique((g.broadcasts ?? []).map { text($0, 80) }.filter { !$0.isEmpty }).prefix(3)
        var rows: [ContextRow] = []
        if !stage.isEmpty { rows.append(.init(kind: .stage, text: stage.joined(separator: " · "))) }
        if !venue.isEmpty { rows.append(.init(kind: .venue, text: venue)) }
        if !channels.isEmpty { rows.append(.init(kind: .broadcast, text: channels.joined(separator: " · "))) }
        if rows.isEmpty, g.dateOnly == nil, g.state == .pre, g.startMs > now { rows.append(.init(kind: .start, text: "", ms: g.startMs)) }
        return rows
    }
}

extension SportsData {
    /// The scoreboards to ask for everything that is on now.
    public var liveLeagues: [String] { SportsPicks.liveKeys(leagues) }
}
