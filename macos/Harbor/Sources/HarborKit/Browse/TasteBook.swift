import Foundation

/// What a title is made of, as far as taste goes (discover/types.ts `ProfileSnapshot`): who made it
/// and who is in it by TMDB's numbers, its genres, themes, decade and language.
public struct TitleMakeup: Hashable, Sendable {
    public var cast: [Int] = []
    public var directors: [Int] = []
    public var creators: [Int] = []
    public var genres: [String] = []
    public var keywords: [Int] = []
    public var decade: String?
    public var language: String?
    /// What its people are called; not part of what is kept of a title.
    public var names: [Int: String] = [:]

    /// All a card knows of its title (profile.ts `profileFromMeta`).
    public init(genres: [String], releaseInfo: String?) {
        self.genres = genres
        decade = Self.decade(releaseInfo)
    }

    /// TMDB's page of a title (`profileFromDetail`). Its genres go by the names the rows are drawn
    /// with, whatever language the page came in.
    init(_ raw: JSON.Object, kind: String, cast: [Int]) {
        self.cast = Array(cast.prefix(5))
        func ids(_ list: [JSON]?) -> [Int] { (list ?? []).compactMap { $0.object?["id"]?.looseInt } }
        let crew = (raw["credits"]?["crew"] ?? raw["aggregate_credits"]?["crew"])?.array ?? []
        var seen = Set<Int>()
        let made = crew.filter { e in e["job"]?.string == "Director" || e["jobs"]?.array?.contains { $0["job"]?.string == "Director" } == true }
        for p in made + (raw.array("created_by") ?? []) + (raw[raw["aggregate_credits"] == nil ? "credits" : "aggregate_credits"]?["cast"]?.array ?? []).prefix(5) {
            if let o = p.object, let id = o.int("id"), let name = o.content("name") { names[id] = name }
        }
        directors = ids(made).filter { seen.insert($0).inserted }
        creators = ids(raw.array("created_by"))
        genres = Genres.names(ids(raw.array("genres")), kind)
        keywords = ids(raw["keywords"]?["keywords"]?.array ?? raw["keywords"]?["results"]?.array)
        decade = Self.decade(raw.content(kind == "movie" ? "release_date" : "first_air_date"))
        language = raw.content("original_language").flatMap { l in let c = l.trimmed.lowercased(); return c.count >= 2 ? c.take(2) : nil }
    }

    static func decade(_ year: String?) -> String? { year.flatMap { Int($0.take(4).prefix(while: \.isNumber)) }.map { "\($0 / 10 * 10)s" } }

    init?(json: JSON?) {
        guard let o = json?.object else { return nil }
        func ids(_ k: String) -> [Int] { (o.array(k) ?? []).compactMap(\.looseInt) }
        cast = ids("cast"); directors = ids("directors"); creators = ids("creators"); keywords = ids("keywords")
        genres = o.strings("genres") ?? []; decade = o.content("decade"); language = o.content("language")
    }

    var json: JSON {
        func ids(_ l: [Int]) -> JSON { .array(l.map { JSON($0) }) }
        var o: JSON.Object = ["cast": ids(cast), "directors": ids(directors), "creators": ids(creators), "genres": .array(genres.map(JSON.string)), "keywords": ids(keywords)]
        if let decade { o["decade"] = .string(decade) }
        if let language { o["language"] = .string(language) }
        return .object(o)
    }
}

/// What a profile did with titles, and what it likes by that (discover/store.ts): the last five
/// hundred things, each weighing by its kind and half as much every ninety days. Kept on this Mac
/// under the current app's name and in its shape.
public struct TasteBook: Sendable {
    public enum Kind: String, Sendable { case open, dwell, play, watchlist, watched, voteUp = "vote_up", voteDown = "vote_down" }

    struct Event: Sendable { var id: String, kind: String, at: Int, makeup: TitleMakeup? }
    private(set) var events: [Event] = []
    /// The people of those titles, for the rows named after them.
    private var names: [Int: String] = [:]

    static let most = 500
    private static let sameWithin = 90_000
    private static let halfLife = 90.0 * 86_400_000
    private static let weights: [String: Double] = ["open": 1, "play": 3, "dwell": 2.5, "watchlist": 4, "watched": 6, "vote_up": 5, "vote_down": -5]

    /// Where every profile's lay together once.
    static let shared = "harbor.discover.v1"
    public static func key(_ profile: String) -> String { "harbor.discover.v1.\(profile)" }

    public init(_ text: String?) {
        guard let o = text.flatMap({ try? JSON(parsing: $0) })?.object else { return }
        events = (o.array("events") ?? []).compactMap { e in
            guard let id = e["id"]?.string, let kind = e["kind"]?.string, let at = e["ts"]?.looseInt else { return nil }
            return Event(id: id, kind: kind, at: at, makeup: TitleMakeup(json: e["meta"]))
        }.suffix(Self.most)
        for (k, v) in o.object("names") ?? .init() { if let id = Int(k), let name = v.string { names[id] = name } }
    }

    /// The same thing done to the same title again within a minute and a half is one.
    public mutating func track(_ id: String, _ kind: Kind, _ makeup: TitleMakeup?, now: Int = nowMs()) {
        guard !id.isEmpty else { return }
        if let people = makeup?.names { names.merge(people) { _, new in new } }
        if let last = events.last, last.id == id, last.kind == kind.rawValue, now - last.at < Self.sameWithin {
            if let makeup { events[events.count - 1].makeup = makeup }
        } else {
            events.append(Event(id: id, kind: kind.rawValue, at: now, makeup: makeup))
            if events.count > Self.most { events.removeFirst(events.count - Self.most) }
        }
    }

    /// What was last learnt of a title, where its card says nothing.
    public func makeup(of id: String) -> TitleMakeup? { events.last { $0.id == id && $0.makeup?.genres.isEmpty == false }?.makeup }

    /// affinity.ts `buildAffinity`.
    public func taste(now: Int = nowMs()) -> Taste {
        var t = Taste()
        for e in events {
            guard let m = e.makeup else { continue }
            let w = (Self.weights[e.kind] ?? 1) * exp(-M_LN2 * Double(max(0, now - e.at)) / Self.halfLife)
            if w == 0 { continue }
            for id in m.cast { t.cast[id, default: 0] += w }
            for id in m.directors { t.directors[id, default: 0] += w * 1.2 }
            for id in m.creators { t.creators[id, default: 0] += w * 1.2 }
            for g in m.genres where !g.isEmpty { t.genres[g, default: 0] += w }
            for k in m.keywords { t.keywords[k, default: 0] += w }
            if let d = m.decade { t.decades[d, default: 0] += w }
            if let l = m.language { t.languages[l, default: 0] += w }
            t.events += 1
        }
        let known = Set(t.makers(2) + t.players(2))
        t.names = names.filter { known.contains($0.key) }
        return t
    }

    public func text(now: Int = nowMs()) -> String {
        let t = taste(now: now)
        func map(_ m: [String: Double]) -> JSON { .object(JSON.Object(m.sorted { $0.key < $1.key }.map { ($0.key, JSON($0.value)) })) }
        func ids(_ m: [Int: Double]) -> JSON { .object(JSON.Object(m.sorted { $0.key < $1.key }.map { (String($0.key), JSON($0.value)) })) }
        let here = Set(events.flatMap { e in e.makeup.map { $0.cast + $0.directors + $0.creators } ?? [] })
        let doc: JSON = [
            "events": .array(events.map { e in
                var o: JSON.Object = ["id": .string(e.id), "kind": .string(e.kind), "ts": JSON(e.at)]
                if let m = e.makeup { o["meta"] = m.json }
                return .object(o)
            }),
            "affinity": [
                "cast": ids(t.cast), "directors": ids(t.directors), "creators": ids(t.creators), "genres": map(t.genres), "keywords": ids(t.keywords),
                "decades": map(t.decades), "languages": map(t.languages), "totalEvents": JSON(t.events), "lastUpdated": JSON(now),
            ],
            "names": .object(JSON.Object(names.filter { here.contains($0.key) }.sorted { $0.key < $1.key }.map { (String($0.key), .string($0.value)) })),
        ]
        return doc.serialized
    }
}

extension Taste {
    /// The heaviest first, those of one weight by number (affinity.ts `topEntries`).
    private static func top(_ m: [Int: Double], _ n: Int) -> [Int] {
        m.sorted { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key }.prefix(n).filter { $0.value > 0 }.map(\.key)
    }
    func makers(_ n: Int) -> [Int] { Self.top(directors.merging(creators, uniquingKeysWith: +), n) }
    func players(_ n: Int) -> [Int] { Self.top(cast, n) }
    func themes(_ n: Int) -> [Int] { Self.top(keywords, n) }

    /// affinity.ts `score` of what a card says: how much its genres and decade are liked.
    func score(_ m: Meta) -> Double {
        let made = TitleMakeup(genres: m.genres, releaseInfo: m.releaseInfo)
        let liked = made.genres.isEmpty ? 0 : made.genres.reduce(0) { $0 + (genres[$1] ?? 0) } / Double(made.genres.count).squareRoot()
        return 0.8 * liked + 0.4 * (made.decade.flatMap { decades[$0] } ?? 0)
    }
}
