import Foundation

public extension SportsData {
    struct Watch: Hashable, Sendable, Identifiable {
        public var provider: WatchProvider
        /// Named by the event itself, rather than the league's usual home.
        public var listed: Bool
        public var id: String { provider.id }
    }

    private static let usual = ["F1": ["f1tv"], "BOXING": ["dazn"], "UFC": ["paramount", "ufc"], "ONE": ["one"], "NBA": ["nba"], "WNBA": ["wnba"], "MLB": ["mlb"], "MLS": ["apple"], "NWSL": ["nwsl"]]
    /// `watchProviders`: a channel's name is matched whole, as WNBA TV isn't NBA TV.
    func watchProviders(_ g: SportsGame) -> [Watch] {
        let names = (g.broadcasts ?? []).map(JS.lowercased)
        let listed = watchProviders.filter { p in
            p.matches.contains { alias in
                let p = JSRegex("(?:^|[^a-z0-9])\(NSRegularExpression.escapedPattern(for: alias))(?=$|[^a-z0-9])", "i")
                return names.contains { p.test($0) }
            }
        }
        let ids = Set(listed.map(\.id)), usual = Self.usual[g.league] ?? []
        return listed.map { Watch(provider: $0, listed: true) } + watchProviders.filter { usual.contains($0.id) && !ids.contains($0.id) }.map { Watch(provider: $0, listed: false) }
    }
}

/// The circuit an event is at (racing-venues.ts): the venue's own name first, then a race's name that means one place only.
public enum RacingVenues {
    private static let marks = JSRegex(#"\p{M}"#, "gu"), other = JSRegex("[^a-z0-9]+", "g"), digit = JSRegex(#"([a-z])(\d)"#, "g")
    static func plain(_ s: String?) -> String {
        let t = other.replacingAll(in: JS.lowercased(marks.replacingAll(in: JS.normalizedNFKD(s ?? ""), with: "")), with: " ")
        return JS.trim(digit.replacing(in: t) { h, m in h.string(m.range(1)!) + " " + h.string(m.range(2)!) })
    }

    private static let nascar = JSRegex("^nascar(?: |$)")
    static func family(_ league: String) -> String? {
        let v = plain(league)
        if ["indy", "indycar", "indycar series", "irl"].contains(v) { return "indy" }
        return nascar.test(v) || ["xfinity", "oreilly", "nascarcup", "nascarxfinity", "nascartrucks", "trucks", "nxs", "ncts"].contains(v) ? "nascar" : nil
    }

    private static let former = JSRegex("belle isle|nashville street|streets of nashville|toronto|bristol dirt"), roads = JSRegex("daytona.*road|road.*daytona|indianapolis.*road|road.*indianapolis")
    private static let road = JSRegex("roval|road course|sonsio|grand prix of indianapolis"), brickyard = JSRegex("indianapolis|brickyard|indy 500|ims road"), charlotte = JSRegex("charlotte|roval"), speedway = JSRegex("^(?:indy-indianapolis|nascar-123)")

    public static func venue(league: String, venue: String? = nil, name: String? = nil, startMs: Int = 0, trackId: Int? = nil, _ data: SportsData = .current, _ days: SportsDays = SportsDays()) -> SportsData.Venue? {
        guard let sport = family(league) else { return nil }
        let place = plain(venue), event = plain(name)
        if place.isEmpty, event.isEmpty, trackId == nil { return nil }
        if sport == "indy", startMs != 0, !days.stamp(startMs).hasPrefix("2026") { return nil }
        let text = "\(place) \(event)"
        // The same place with another layout is another circuit; none is better than the wrong one.
        if former.test(text) || (sport == "nascar" && roads.test(text)) { return nil }
        let rows = data.racingVenues.filter { $0.leagues.contains(sport) }
        if sport == "nascar", let trackId, let row = rows.first(where: { $0.id == "nascar-\(trackId)" }) { return row }
        let wantsRoad = road.test(text), atIndianapolis = brickyard.test(text), atCharlotte = sport == "nascar" && charlotte.test(text)
        func has(_ a: String, _ b: String) -> Bool { " \(a) ".contains(" \(b) ") }
        let ranked = rows.compactMap { row -> (SportsData.Venue, Int)? in
            let twoLayouts = (atIndianapolis && speedway.test(row.id)) || (atCharlotte && ["nascar-162", "nascar-210"].contains(row.id))
            if twoLayouts, wantsRoad != (row.layout == "road") { return nil }
            let score = ([row.name] + row.aliases).map(plain).map { n in
                if !place.isEmpty, place == n { return 1000 + n.length }
                if !place.isEmpty, has(place, n) { return 500 + n.length }
                if !event.isEmpty, event == n { return 400 + n.length }
                return !event.isEmpty && has(event, n) && (n.contains(" ") || event.hasSuffix("at \(n)") || n == "roval") ? 200 + n.length : 0
            }.max() ?? 0
            return score == 0 ? nil : (row, score)
        }.stableSorted { $0.1 > $1.1 }
        return ranked.count == 1 || (ranked.count > 1 && ranked[0].1 != ranked[1].1) ? ranked[0].0 : nil
    }

    public static func venue(of g: SportsGame, _ data: SportsData = .current, _ days: SportsDays = SportsDays()) -> SportsData.Venue? {
        venue(league: g.league, venue: g.context?.venue, name: g.context?.name, startMs: g.startMs, data, days)
    }
}
