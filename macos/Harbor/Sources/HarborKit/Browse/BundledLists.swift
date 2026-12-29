import Foundation

/// The files the app brings along: the lists critics and libraries keep, the awards, the studios
/// and networks. They are the released app's own (macos/scripts/build-app.sh copies them), read
/// when a page first needs them. Without them, as when run outside its bundle, nothing is listed.
public struct BundledFiles: Sendable {
    let read: @Sendable (String) -> Data?

    public init(_ read: @escaping @Sendable (String) -> Data?) { self.read = read }

    public init(folder: URL?) { self.init { name in folder.flatMap { try? Data(contentsOf: $0.appendingPathComponent(name), options: .mappedIfSafe) } } }

    public static let app = BundledFiles(folder: Bundle.main.resourceURL?.appendingPathComponent("Lists"))

    func decode<T: Decodable>(_ type: T.Type, _ name: String) -> T? { read(name).flatMap { try? JSONDecoder().decode(type, from: $0) } }
}

/// A list someone keeps (lib/curated): a newspaper's hundred, a festival's winners, a library's
/// registry. Its first titles come with it, the rest from `BundledLists.items`.
public struct CuratedList: Hashable, Sendable, Identifiable {
    public enum Ordering: String, Decodable, Sendable { case ranked, spine, unordered, awarded }
    public struct Source: Hashable, Decodable, Sendable { public var name: String; public var url: String }

    public struct Item: Hashable, Decodable, Sendable, Identifiable {
        public var imdb: String
        public var title: String
        public var rank: Int?
        public var year: Int?
        /// The year it was given the prize.
        public var awardYear: Int?
        public var type: String?
        public var note: String?
        public var id: String { imdb }
    }

    /// A film about the list.
    public struct Companion: Hashable, Decodable, Sendable { public var youtubeId: String; public var title: String; var forRank: Int? }

    public struct Seed: Hashable, Decodable, Sendable {
        var id: String, title: String, curator: String, blurb: String
        var ordering: Ordering
        var kind: String
        var source: Source?
        var logo: String?
        var discoverRow: Bool?
        var brand: String?
        var prose: Bool?
        var publishedYear: Int?
        var companion: Companion?
        var badge: String?
    }

    let seed: Seed
    public let count: Int
    /// The day it was last read from its source: "2026-09-26".
    public let snapshot: String
    public let head: [Item]
    let spines: [String: Int]

    public var id: String { seed.id }
    public var title: String { seed.title }
    public var curator: String { seed.curator }
    public var blurb: String { seed.blurb }
    public var ordering: Ordering { seed.ordering }
    public var source: Source? { seed.source }
    /// A file in "Lists/logos", to be drawn in one colour.
    public var logo: String? { seed.logo }
    /// Shown as a row of its titles on Discover; the others share a row of tiles.
    public var isRow: Bool { seed.discoverRow == true }
    /// Each title comes with a text of its own.
    public var isProse: Bool { seed.prose == true }
    public var published: Int? { seed.publishedYear }
    var isOfShows: Bool { seed.kind == "series" }
    var companion: Companion? { seed.companion }
    /// What a title that won the list's prize is said to have: "Golden Shell".
    var badge: String? { seed.badge }
    var isRegistry: Bool { id == "national-film-registry" }
    func spine(_ imdb: String) -> Int? { spines[imdb] }

    /// The artwork is Stremio's, which has some for every IMDb title.
    public func meta(_ i: Item) -> Meta {
        Meta(id: i.imdb, type: i.type ?? (seed.kind == "series" ? "series" : "movie"), name: i.title, poster: "https://images.metahub.space/poster/small/\(i.imdb)/img",
             background: Self.backdrop(i.imdb), releaseInfo: i.year.map(String.init))
    }

    static func backdrop(_ imdb: String) -> String { "https://images.metahub.space/background/medium/\(imdb)/img" }

    public var backdrops: [String] { head.map { Self.backdrop($0.imdb) } }

    /// registry.ts `cardBadge`: the place, the spine number, or the year of the prize.
    public func badge(_ i: Item) -> String? {
        switch ordering {
        case .ranked: i.rank.map(String.init)
        case .spine: spines[i.imdb].map(String.init)
        case .awarded: i.awardYear.map(String.init)
        case .unordered: nil
        }
    }

    public enum Sort: String, CaseIterable, Sendable { case order, title, newest, oldest }

    /// list-grid.tsx `sortItems`.
    public static func sorted(_ items: [Item], _ sort: Sort) -> [Item] {
        switch sort {
        case .order: items
        case .title: items.stableSorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .newest: items.stableSorted { ($0.year ?? 0) > ($1.year ?? 0) }
        case .oldest: items.stableSorted { ($0.year ?? 0) < ($1.year ?? 0) }
        }
    }
}

/// What the Library of Congress says about a film in its registry (lib/film-registry).
public struct RegistryNote: Hashable, Sendable, Decodable {
    public struct Essay: Hashable, Sendable, Decodable { public var by: String?; public var url: String }
    public struct Credit: Hashable, Sendable, Decodable {
        public var role: String
        public var names: [String]
        public init(from decoder: Decoder) throws {
            var c = try decoder.unkeyedContainer()
            role = try c.decode(String.self)
            names = try c.decode([String].self)
        }
    }
    public var years: String?
    public var note: String?
    public var essay: Essay?
    public var crew: [Credit]?
}

/// A studio or a network with the size of its catalogue (tmdb-brands.ts), and pictures from it.
public struct Brand: Hashable, Sendable, Identifiable, Decodable {
    public enum Kind: String, Sendable, CaseIterable { case studio, network }

    private enum CodingKeys: String, CodingKey { case number = "i", name = "n", logoPath = "l", country = "c", media = "m", score = "s", count = "k", span = "y", rating = "r", genreIds = "g", art = "a" }
    public let number: Int
    public let name: String
    let logoPath: String?
    public let country: String?
    let media: String
    let score: Double
    public let count: Int
    /// "1975 to 2026"
    public let span: String
    public let rating: Double?
    public let genreIds: [Int]
    let art: [String]

    public var id: String { "\(kind)-\(number)" }
    /// "movie" or "tv"
    public var kind: String { media == "t" ? "tv" : "movie" }
    public var logo: String? { logoPath.map { tmdbImage($0, "w300") } }
    public var pictures: [String] { art.map { tmdbImage($0, "w342") } }

    public enum Sort: String, CaseIterable, Sendable { case popular, titles, rated, alpha }

    /// brands.tsx: those of a country, or with the words in their name, in one of four orders.
    public static func sorted(_ all: [Brand], _ sort: Sort, country: String? = nil, text: String = "") -> [Brand] {
        let q = text.trimmed.lowercased()
        let list = all.filter { (country == nil || $0.country == country) && (q.isEmpty || $0.name.lowercased().contains(q)) }
        return switch sort {
        case .popular: list
        case .titles: list.stableSorted { $0.count > $1.count }
        case .rated: list.stableSorted { ($0.rating ?? 0, $0.score) > ($1.rating ?? 0, $1.score) }
        case .alpha: list.stableSorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// The countries most of them are from.
    public static func countries(_ all: [Brand]) -> [String] {
        var counts: [String: Int] = [:], order: [String] = []
        for c in all.compactMap(\.country) { if counts[c] == nil { order.append(c) }; counts[c, default: 0] += 1 }
        return Array(order.stableSorted { counts[$0]! > counts[$1]! }.prefix(10))
    }
}

/// Reads the bundled lists, away from the main thread.
public actor BundledLists {
    private struct Index: Decodable {
        struct Entry: Decodable { var id: String; var count: Int; var snapshotDate: String; var head: [CuratedList.Item] }
        var lists: [Entry]
    }
    private struct Names: Decodable { var lists: [CuratedList.Seed]; var awards: [Award]; var animeAwards: [Award]? }
    private struct Whole: Decodable { var items: [CuratedList.Item] }
    private struct Spines: Decodable { var spines: [String: Int] }
    private struct Notes: Decodable { var entries: [String: RegistryNote] }
    private struct Inductions: Decodable { var inductions: [String: Int] }
    private struct Brands: Decodable { var studio: [Brand]; var network: [Brand] }

    nonisolated let files: BundledFiles
    private var names: Names?
    private var known: [CuratedList]?

    public init(_ files: BundledFiles = .app) { self.files = files }

    private func seeds() -> Names {
        if let names { return names }
        let n = files.decode(Names.self, "lists.json") ?? Names(lists: [], awards: [])
        names = n
        return n
    }

    /// Every list, in the released app's order.
    public func lists() -> [CuratedList] {
        if let known { return known }
        let entries = Dictionary((files.decode(Index.self, "index.json")?.lists ?? []).map { ($0.id, $0) }) { a, _ in a }
        let spines = files.decode(Spines.self, "criterion-spine.json")?.spines ?? [:]
        let out = seeds().lists.compactMap { s in
            entries[s.id].flatMap { e in e.head.isEmpty ? nil : CuratedList(seed: s, count: e.count, snapshot: e.snapshotDate, head: e.head, spines: s.ordering == .spine ? spines : [:]) }
        }
        known = out
        return out
    }

    /// All of a list's titles; its first ones, should its file be missing.
    public func items(_ list: CuratedList) -> [CuratedList.Item] {
        if list.head.count >= list.count { return list.head }
        let all = files.decode(Whole.self, "\(list.id).json")?.items ?? []
        return all.isEmpty ? list.head : all
    }

    public func registry() -> (notes: [String: RegistryNote], years: [String: Int]) {
        (files.decode(Notes.self, "entries.json")?.entries ?? [:], files.decode(Inductions.self, "inductions.json")?.inductions ?? [:])
    }

    public func awards() -> [Award] { seeds().awards }

    /// The five ceremonies for anime, the best known first.
    public func animeAwards() -> [Award] { seeds().animeAwards ?? [] }

    /// The best known ones, or with `all` every one there is.
    public func brands(_ kind: Brand.Kind, all: Bool = false) -> [Brand] {
        let b = files.decode(Brands.self, all ? "brand-index.json" : "brand-index-top.json")
        return (kind == .studio ? b?.studio : b?.network) ?? []
    }
}
