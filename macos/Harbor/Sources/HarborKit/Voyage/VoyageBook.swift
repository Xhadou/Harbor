import Foundation

/// A short run of films somebody means to finish (voyage/types.ts): first picked one of three at a
/// time, then watched one after the other.
public struct Voyage: Sendable, Equatable {
    public enum Phase: String, Sendable { case building, sailing }

    public private(set) var id: String
    public var themeId: String
    public var length: Int
    public var phase: Phase
    /// What may still come up, and what was picked.
    public var pool: [Meta]
    public var route: [String]
    /// The three to choose from.
    public var headings: [String]
    var seen: [String]
    /// How often viewers of what was picked are sent to each.
    var votes: [String: Int]
    var enriched: [String]
    var round: Int
    /// As it was read: what this app doesn't know stays in it.
    fileprivate var raw: JSON.Object

    init(theme: VoyageTheme, length: Int, pool: [Meta], now: Int) {
        id = "v-\(now)"; themeId = theme.id; self.length = length; phase = .building; self.pool = pool
        route = []; headings = []; seen = []; votes = [:]; enriched = []; round = 0
        raw = ["themeLabel": .string(theme.label), "tagline": .string(theme.tagline), "accent": .string(theme.accent), "createdAt": JSON(now), "playedIds": []]
    }

    /// One written before voyages had two parts was under way as soon as it had a film (`adopt`).
    init?(_ o: JSON.Object?) {
        guard let o, let id = o.content("id"), let theme = o.content("themeId") else { return nil }
        raw = o
        self.id = id; themeId = theme
        route = o.strings("routeIds") ?? []; headings = o.strings("headingIds") ?? []; seen = o.strings("seen") ?? []; enriched = o.strings("enrichedPicks") ?? []
        pool = (o.array("pool") ?? []).compactMap(Meta.init(json:)).filter { !$0.id.isEmpty }
        votes = (o.object("recVotes") ?? .init()).reduce(into: [:]) { if let n = $1.value.looseInt { $0[$1.key] = n } }
        round = o.int("poolRound") ?? 0
        length = o.int("targetLength") ?? 5
        if let p = o.content("phase").flatMap(Phase.init) { phase = p } else {
            phase = route.isEmpty ? .building : .sailing
            if phase == .sailing { length = route.count; raw["playedIds"] = .array(route.map(JSON.string)) }
        }
    }

    var json: JSON {
        var o = raw
        func list(_ l: [String]) -> JSON { .array(l.map(JSON.string)) }
        o["id"] = .string(id); o["themeId"] = .string(themeId); o["targetLength"] = JSON(length); o["phase"] = .string(phase.rawValue)
        o["pool"] = .array(pool.map(\.voyageCard)); o["routeIds"] = list(route); o["headingIds"] = list(headings); o["seen"] = list(seen); o["enrichedPicks"] = list(enriched)
        o["recVotes"] = .object(JSON.Object(votes.sorted { $0.key < $1.key }.map { ($0.key, JSON($0.value)) }))
        if round > 0 { o["poolRound"] = JSON(round) }
        // Asking for more ends with the app that asked.
        o["poolFilling"] = nil
        return .object(o)
    }

    public func film(_ id: String) -> Meta? { pool.first { $0.id == id } }
    public var picked: [Meta] { route.compactMap(film) }
    public var choices: [Meta] { headings.compactMap(film) }
    public var isReady: Bool { phase == .building && route.count >= length }
    public var isStuck: Bool { phase == .building && !isReady && headings.isEmpty }
    public var theme: VoyageTheme? { VoyageTheme.named(themeId) }

    /// What to go on with: a film left part-way before one not begun.
    public func next(_ done: (Meta) -> Bool, begun: (Meta) -> Bool) -> Meta? {
        let left = picked.filter { !done($0) }
        return left.first(where: begun) ?? left.first
    }
}

private extension Meta {
    /// What a voyage keeps of a film.
    var voyageCard: JSON {
        var o: JSON.Object = ["id": .string(id), "type": .string(type), "name": .string(name)]
        for (k, v) in [("poster", poster), ("background", background), ("logo", logo), ("description", description), ("releaseInfo", releaseInfo), ("imdbRating", imdbRating), ("runtime", runtime), ("imdb_id", imdbId)] { if let v { o[k] = .string(v) } }
        if !genres.isEmpty { o["genres"] = .array(genres.map(JSON.string)) }
        return .object(o)
    }
}

/// A profile's voyage and the days in a row it was at one (voyage/store.ts), kept on this Mac in the
/// current app's shape. There one voyage is everybody's.
public struct VoyageBook: Sendable {
    public private(set) var active: Voyage?
    public private(set) var streak = 0
    private var lastSail: String?
    private var raw = JSON.Object()

    static let shared = "harbor.voyage.v1"
    public static func key(_ profile: String) -> String { "harbor.voyage.v1.\(profile)" }

    public init(_ text: String?) {
        guard let o = text.flatMap({ try? JSON(parsing: $0) })?.object else { return }
        raw = o
        active = Voyage(o.object("active")); streak = o.int("streak") ?? 0; lastSail = o.content("lastSail")
    }

    public var text: String {
        var o = raw
        o["active"] = active?.json ?? .null; o["streak"] = JSON(streak); o["lastSail"] = lastSail.map(JSON.string) ?? .null
        return JSON.object(o).serialized
    }

    /// A number of 0..<1.
    public typealias Chance = () -> Double
    public static func dice() -> Double { .random(in: 0..<1) }

    /// Fewer films than four are no voyage.
    public static let fewest = 4

    public mutating func begin(_ theme: VoyageTheme, length: Int, pool: [Meta], seen: SeenTitles, clock: BrowseClock = BrowseClock(), chance: Chance = dice) -> Bool {
        guard pool.count >= Self.fewest else { return false }
        var v = Voyage(theme: theme, length: length, pool: pool, now: clock.now())
        Self.deal(&v, seen, chance)
        active = v
        sail(clock)
        return true
    }

    /// Takes a film. `related` is what its viewers like, where that is known by now.
    public mutating func choose(_ id: String, related: [Meta]?, seen: SeenTitles, clock: BrowseClock = BrowseClock(), chance: Chance = dice) {
        guard var v = active, v.phase == .building, !v.route.contains(id), !v.isReady else { return }
        v.route.append(id)
        if let related, !related.isEmpty, v.film(id) != nil, !v.enriched.contains(id) { Self.merge(&v, related, after: id, seen) }
        if v.isReady { v.headings = [] } else { Self.deal(&v, seen, chance) }
        active = v
        sail(clock)
    }

    /// What viewers of the last pick like came after the next three were dealt: they are dealt anew.
    public mutating func learn(_ related: [Meta], after id: String, voyage: String, picks: Int, seen: SeenTitles, chance: Chance = dice) {
        guard !related.isEmpty, var v = active, v.id == voyage, v.phase == .building, !v.isReady, v.route.count == picks, v.route.last == id, !v.enriched.contains(id) else { return }
        Self.merge(&v, related, after: id, seen)
        Self.deal(&v, seen, chance)
        active = v
    }

    public mutating func undo(seen: SeenTitles, chance: Chance = dice) {
        guard var v = active, v.phase == .building, !v.route.isEmpty else { return }
        v.route.removeLast()
        Self.deal(&v, seen, chance)
        active = v
    }

    /// Three others; false when there are fewer than three left, and more are to be asked for.
    public mutating func others(seen: SeenTitles, chance: Chance = dice) -> Bool {
        guard var v = active, v.phase == .building else { return true }
        let next = Self.ranked(v, not: Set(v.route + v.headings), seen, chance)
        if !next.isEmpty { Self.show(&v, next); active = v }
        return next.count >= 3
    }

    /// The number of the next pages to ask for.
    public var nextRound: Int { (active?.round ?? 0) + 1 }

    public mutating func add(_ films: [Meta], round: Int, voyage: String, seen: SeenTitles, chance: Chance = dice) {
        guard var v = active, v.id == voyage, v.phase == .building else { return }
        v.round = round
        let have = Set(v.pool.map(\.id)), genre = v.theme?.genre
        let fresh = films.filter { !have.contains($0.id) && $0.isOf(genre) }
        if !fresh.isEmpty {
            v.pool += fresh
            let next = Self.ranked(v, not: Set(v.route + v.headings), seen, chance)
            if !next.isEmpty { Self.show(&v, next) }
        }
        active = v
    }

    public mutating func launch(clock: BrowseClock = BrowseClock()) {
        guard var v = active, v.phase == .building, !v.route.isEmpty else { return }
        (v.phase, v.headings, v.length) = (.sailing, [], v.route.count)
        active = v
        sail(clock)
    }

    public mutating func end() { active = nil }

    /// A day at sea: the next one in a row, or the first.
    private mutating func sail(_ clock: BrowseClock) {
        func day(_ ms: Int) -> String { let w = clock.wall(ms); return "\(w.year)-\(w.month)-\(w.day)" }
        let now = clock.now(), w = clock.wall(now), today = day(now)
        guard lastSail != today else { return }
        // Yesterday by the calendar, whatever the clocks did in between.
        let before = ISODate.civil(fromDays: ISODate.days(year: w.year, month: w.month, day: w.day) - 1)
        streak = lastSail == "\(before.year)-\(before.month)-\(before.day)" ? streak + 1 : 1
        lastSail = today
    }

    // MARK: Which three

    private static func deal(_ v: inout Voyage, _ seen: SeenTitles, _ chance: Chance) { show(&v, ranked(v, not: Set(v.route), seen, chance)) }

    private static func show(_ v: inout Voyage, _ ids: [String]) {
        v.headings = ids
        for id in ids where !v.seen.contains(id) { v.seen.append(id) }
    }

    /// First what viewers of the picks like, then what is of their kind, what wasn't offered yet, and chance.
    private static func ranked(_ v: Voyage, not used: Set<String>, _ gone: SeenTitles, _ chance: Chance) -> [String] {
        var kinds: [String: Double] = [:]
        for m in v.picked { for g in m.genres { kinds[g, default: 0] += 1 } }
        let offered = Set(v.seen)
        return v.pool.filter { !used.contains($0.id) && !gone.bars($0.id) }
            .map { m in (id: m.id, score: Double(v.votes[m.id] ?? 0) * 6 + m.genres.reduce(0) { $0 + (kinds[$1] ?? 0) } * 1.5 + (offered.contains(m.id) ? 0 : 2) + chance()) }
            .stableSorted { $0.score > $1.score }.prefix(3).map(\.id)
    }

    private static func merge(_ v: inout Voyage, _ related: [Meta], after id: String, _ seen: SeenTitles) {
        let genre = v.theme?.genre
        var had = Set(v.pool.map(\.id))
        // Cinemeta and TMDB know a film by different numbers: by its name and year it is one.
        func same(_ m: Meta) -> String { "\(m.name.watchKey)|\(m.year ?? 0)" }
        var known = Dictionary(v.pool.map { (same($0), $0.id) }) { a, _ in a }
        for m in related where m.sails(seen) && m.isOf(genre) {
            let it = had.contains(m.id) ? m.id : known[same(m)] ?? m.id
            v.votes[it, default: 0] += 1
            if had.insert(it).inserted { v.pool.append(m); known[same(m)] = it }
        }
        v.enriched.append(id)
    }
}

extension SeenTitles {
    func bars(_ id: String) -> Bool { ids.contains(id) || refused.contains(id) }
}

private extension Meta {
    func isOf(_ genre: String?) -> Bool { genre.map { g in genres.contains { $0.lowercased() == g.lowercased() } } ?? true }
    func sails(_ seen: SeenTitles) -> Bool { !id.isEmpty && poster?.isEmpty == false && !name.isEmpty && !seen.bars(id) && !seen.has(self) }
}

extension Browsing {
    private static let most = 40, page = 50, pages = 16

    /// Films to choose a voyage from (voyage/generate.ts): the theme's own, and between them what
    /// Cinemeta has of its genre now; not `live`, only its own.
    public func voyagePool(_ theme: VoyageTheme, seen: SeenTitles, live wanted: Bool = true, chance: @escaping VoyageBook.Chance = VoyageBook.dice) async -> [Meta] {
        async let own = seeds(theme, seen)
        let found = wanted ? await onSail(theme, seen, from: 0) : []
        let live = shuffled(found, after: await own, chance)
        var out: [Meta] = [], had = Set<String>()
        for i in 0..<max(live.first.count, live.second.count) {
            for l in [live.first, live.second] where i < l.count && had.insert(l[i].id).inserted { out.append(l[i]) }
        }
        return Array(out.prefix(Self.most))
    }

    /// Others, from further down; round 1 is the first.
    public func deeperVoyagePool(_ theme: VoyageTheme, round: Int, seen: SeenTitles, chance: VoyageBook.Chance = VoyageBook.dice) async -> [Meta] {
        var live = await onSail(theme, seen, from: max(1, round) * (Self.pages / 2))
        if live.isEmpty { live = await onSail(theme, seen, from: 0) }
        return Array(shuffle(live, chance).prefix(Self.most))
    }

    private func shuffled(_ live: [Meta], after own: [Meta], _ chance: VoyageBook.Chance) -> (first: [Meta], second: [Meta]) {
        let first = shuffle(own, chance)
        return (first, shuffle(live, chance))
    }

    private func shuffle(_ l: [Meta], _ chance: VoyageBook.Chance) -> [Meta] {
        var a = l
        for i in stride(from: a.count - 1, to: 0, by: -1) { a.swapAt(i, Int(chance() * Double(i + 1))) }
        return a
    }

    private func seeds(_ theme: VoyageTheme, _ seen: SeenTitles) async -> [Meta] {
        let client = AddonClient(http: http)
        return await withTaskGroup(of: (Int, Meta?).self) { group in
            for (i, id) in theme.seeds.enumerated() { group.addTask { (i, (try? await client.meta(at: Stremio.cinemeta, type: "movie", id: id)) ?? nil) } }
            var out = [Meta?](repeating: nil, count: theme.seeds.count)
            for await (i, m) in group { out[i] = m }
            return shown(out.compactMap { $0 }).filter { $0.sails(seen) }
        }
    }

    /// Page after page until there are forty; two empty ones are the end.
    private func onSail(_ theme: VoyageTheme, _ seen: SeenTitles, from start: Int) async -> [Meta] {
        var out: [Meta] = [], had = Set<String>(), empty = 0
        for i in 0..<Self.pages where out.count < Self.most && empty < 2 && !Task.isCancelled {
            let list = shown((try? await cinemeta.top("movie", genre: theme.genre, skip: (start + i) * Self.page)) ?? [])
            if list.isEmpty { empty += 1; continue }
            empty = 0
            for m in Self.leading(list.filter { $0.sails(seen) && !had.contains($0.id) }, theme.genre) where had.insert(m.id).inserted { out.append(m) }
        }
        return out
    }

    /// Films that are of the genre first of all; the others of it only where those are few.
    private static func leading(_ l: [Meta], _ genre: String?) -> [Meta] {
        guard let genre else { return l }
        let lead = l.filter { $0.genres.first?.lowercased() == genre.lowercased() }
        guard lead.count < 6 else { return lead }
        let have = Set(lead.map(\.id))
        return lead + l.filter { !have.contains($0.id) && $0.isOf(genre) }
    }

    /// What viewers of a film like (voyage/affinity.ts); `number` is TMDB's for it.
    public func voyageRelated(_ number: Int) async -> [Meta] {
        async let liked = try? tmdb.titles("movie/\(number)/recommendations", kind: "movie"), like = try? tmdb.titles("movie/\(number)/similar", kind: "movie")
        var had = Set<String>()
        return await Array(shown(((liked ?? []) + (like ?? [])).cards).filter { !$0.name.isEmpty && had.insert($0.id).inserted }.prefix(15))
    }
}
