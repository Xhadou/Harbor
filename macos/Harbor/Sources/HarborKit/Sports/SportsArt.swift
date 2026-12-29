import Foundation

/// The pictures of an event the schedule doesn't bring: fighters' portraits, and for a few leagues
/// the league's own banner (hub-artwork.ts). Asked for only by what is on screen.
public actor SportsArt {
    public struct Art: Codable, Hashable, Sendable {
        public var backdrop: String?, home: String?, away: String?
        public init() {}
    }
    private struct Entry: Codable { var at: Int; var whole: Bool; var art: Art }
    private static let leagues = ["F1": "4370", "NBA": "4387", "EPL": "4328", "UFC": "4443", "BOXING": "4445"]
    private static let file = "artwork.json", keep = 7 * 86_400_000
    private static let unnamed = JSRegex(#"\b(?:TBA|TBD)\b"#, "i"), number = JSRegex(#"^\d+$"#)

    private let feed: SportsFeed, shelf: SportsShelf
    private var kept: [String: Entry]?
    private var running: [String: Task<Entry, Never>] = [:]

    public init(_ feed: SportsFeed, folder: URL? = nil) { self.feed = feed; shelf = SportsShelf(folder: folder) }

    static func web(_ s: String?) -> String? { s.flatMap { $0.count <= 2048 && $0.hasPrefix("https://") ? $0 : nil } }

    /// Bouts of one evening share its id but not its fighters.
    public static func key(_ g: SportsGame) -> String {
        let event = "\(g.league):\((g.context?.id).flatMap(\.nilIfEmpty) ?? g.eventId)"
        return g.league == "UFC" ? "\(event):\(g.home.id):\(g.away.id)" : event
    }

    public func art(_ g: SportsGame) async -> Art {
        guard g.league == "UFC" || (g.artwork == nil && Self.leagues[g.league] != nil) else { return Art() }
        let key = g.league == "UFC" ? Self.key(g) : "league:\(g.league)", feed = feed
        if kept == nil { kept = shelf.read([String: Entry].self, Self.file) ?? [:] }
        let now = feed.days.now()
        if let e = kept?[key], now - e.at < (e.whole ? 86_400_000 : 60_000), now >= e.at { return e.art }
        if let t = running[key] { return await t.value.art }
        let task = Task { () -> Entry in
            var art = Art(), whole = true
            if g.league == "UFC" {
                async let h = Self.portrait(g.home, feed), a = Self.portrait(g.away, feed)
                (art.home, art.away) = await (h, a)
                whole = art.home != nil && art.away != nil
            } else {
                art.backdrop = Self.web(((try? await feed.db.get("lookupleague.php?id=\(Self.leagues[g.league]!)"))?["leagues"]?[0]?["strFanart1"])?.string)
                whole = art.backdrop != nil
            }
            return Entry(at: now, whole: whole, art: art)
        }
        running[key] = task
        let e = await task.value
        running[key] = nil
        kept?[key] = e
        kept = kept?.filter { now - $0.value.at < Self.keep }
        while let all = kept, all.count > 40, let old = all.min(by: { $0.value.at < $1.value.at })?.key { kept?[old] = nil }
        shelf.write(kept ?? [:], Self.file)
        return e.art
    }

    private static func portrait(_ s: SportsSide, _ feed: SportsFeed) async -> String? {
        guard number.test(s.id), !unnamed.test(s.name) else { return nil }
        let j = await feed.http.jsonOrNil("\(SportsFeed.core)/mma/leagues/ufc/athletes/\(s.id)")
        return web(j?["images"]?[0]?["href"]?.string) ?? web(s.logo)
    }

    /// Which of the app's own neutral pictures stands behind an event (sports-hero-scenery.tsx, racing-default-photo.ts).
    public static func scene(group: String, league: String?) -> String {
        guard group == "motorsport" else { return scenes.contains(group) ? group : "soccer" }
        return switch league ?? "" {
        case "NASCAR", "NXS", "NCTS", "ARCA": "racing-stockcar"
        case "INDY", "INDYCAR": "racing-indycar"
        case "MXGP", "SMX": "racing-motocross"
        case "MOTOGP", "MOTO2", "MOTO3", "WORLDSBK", "WORLDSSP": "motorcycle"
        case "WRC", "WORLDRX": "racing-rally"
        case "DAKAR": "racing-desert"
        case "NHRA": "racing-drag"
        case "WEC", "IMSA", "DTM", "SUPERGT": "racing-endurance"
        default: "racing-formula"
        }
    }
    private static let scenes: Set<String> = [
        "soccer", "football", "basketball", "baseball", "hockey", "combat", "boxing", "motorcycle", "pickleball", "tennis", "golf", "rugby", "cricket", "aussie", "lacrosse",
        "esports", "volleyball", "handball", "badminton", "tabletennis", "snooker", "darts", "netball", "fieldhockey", "cycling", "winter", "athletics", "softball",
    ]
}

/// Where a bout stands on its card (fight-card.ts).
public struct FightInfo: Hashable, Sendable {
    public enum Section: String, CaseIterable, Sendable { case main = "Main card", prelims = "Prelims", early = "Early prelims", card = "Fight card" }
    public var section = Section.card
    public var order = 99
    public var weight = ""

    init() {}
    init(_ j: JSON) {
        let name = JS.lowercased(j["cardSegment"]?["name"]?.string ?? ""), words = JS.lowercased(j["cardSegment"]?["description"]?.string ?? "")
        section = name == "prelims2" || words.contains("early") ? .early : name == "prelims" || words.contains("prelim") ? .prelims : name == "main" || words.contains("main") ? .main : .card
        order = j["matchNumber"]?.int.flatMap { $0 == 0 ? nil : $0 } ?? 99
        weight = j["type"]?["text"]?.string ?? j["type"]?["abbreviation"]?.string ?? ""
    }
}

extension SportsBoard {
    /// `scheduleEvents`: a fight night is one line of the schedule, with its bouts in it.
    public static func evenings(_ games: [SportsGame]) -> [[SportsGame]] {
        var order: [String] = [], groups: [String: [SportsGame]] = [:]
        for g in games {
            let event = ["UFC", "PFL", "BELL", "LFA"].contains(g.league) ? g.context?.id.nilIfEmpty : nil
            let key = "\(g.league):\(event ?? g.eventId)"
            if groups[key] == nil { order.append(key) }
            if groups[key]?.contains(where: { $0.eventId == g.eventId }) != true { groups[key, default: []].append(g) }
        }
        return order.map { groups[$0]! }
    }
}

extension SportsFeed {
    /// The bouts of a card, as they are found out; ids are "event|bout".
    public func fights(_ games: [SportsGame]) async -> [String: FightInfo] {
        guard let path = games.first.flatMap({ data.league(tag: $0.league) })?.path, let league = JS.split(path, "/").last else { return [:] }
        return await withTaskGroup(of: (String, FightInfo)?.self) { group in
            var rest = games[...]
            func start() {
                guard let g = rest.popFirst() else { return }
                let ids = JS.split(g.eventId, "|")
                group.addTask {
                    guard ids.count == 2, ids.allSatisfy({ !$0.isEmpty && $0.allSatisfy(\.isNumber) }) else { return nil }
                    return await http.jsonOrNil("\(Self.core)/mma/leagues/\(league)/events/\(ids[0])/competitions/\(ids[1])", seconds: 7).map { (g.id, FightInfo($0)) }
                }
            }
            for _ in 0..<3 { start() }
            var out: [String: FightInfo] = [:]
            while let next = await group.next() { if let next { out[next.0] = next.1 }; start() }
            return out
        }
    }
}
