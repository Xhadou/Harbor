import Foundation

/// The library's Media Servers page: which of the titles show, and in what order
/// (media-servers-tab.tsx, filter-preferences.ts).
public struct ServerShelf: Hashable, Sendable {
    public enum Kind: String, Sendable { case all, movie, series, collections }

    public enum Sort: String, Sendable, CaseIterable {
        case added, title, year, rating, runtime
        public var label: String {
            switch self {
            case .added: trKey("Date added")
            case .title: trKey("Title")
            case .year: trKey("Year")
            case .rating: trKey("Rating")
            case .runtime: trKey("Duration")
            }
        }
    }

    public var kind = Kind.all
    public var genres: Set<String> = []
    public var sort = Sort.added
    public var descending = true
    public var server: String?
    public var library: String?
    public var text = ""

    public init() {}

    static func key(_ section: String, _ profile: String) -> String { "library.filters.\(section).\(profile)" }

    /// As they were left; the typed word isn't kept.
    public init(_ store: any Store, section: String, profile: String) {
        guard let o = store.string(Self.key(section, profile)).flatMap({ try? JSON(parsing: $0) })?.object else { return }
        kind = o.string("type").flatMap(Kind.init) ?? .all
        genres = Set(o.strings("genres") ?? [])
        sort = o.string("sort").flatMap(Sort.init) ?? .added
        descending = o.string("sortDir") != "asc"
        server = o.string("server").flatMap { $0 == "all" ? nil : $0 }
        library = o.string("library").flatMap { $0 == "all" ? nil : $0 }
    }

    public func keep(_ store: any Store, section: String, profile: String) {
        let o: JSON.Object = ["type": .string(kind.rawValue), "genres": .array(genres.sorted().map(JSON.string)), "sort": .string(sort.rawValue),
                              "sortDir": .string(descending ? "desc" : "asc"), "server": .string(server ?? "all"), "library": .string(library ?? "all")]
        store.set(JSON.object(o).serialized, for: Self.key(section, profile))
    }

    private var needle: String { text.trimmingCharacters(in: .whitespaces) }

    /// `settled`: false while a server is being read, when titles keep the order they came in, so
    /// nothing moves from under the pointer.
    public func shown(_ titles: [ServerTitle], in kind: Kind? = nil, settled: Bool = true) -> [ServerTitle] {
        let kind = kind ?? self.kind, needle = needle
        let some = titles.filter { (t: ServerTitle) -> Bool in
            if kind == .movie || kind == .series, t.kind.rawValue != kind.rawValue { return false }
            if let server, !t.connections.contains(server) { return false }
            if let library, !t.libraries.contains(where: { $0.hasSuffix(":\(library)") }) { return false }
            return genres.isSubset(of: t.genres) && (needle.isEmpty || t.name.localizedCaseInsensitiveContains(needle))
        }
        return settled ? sorted(some) : some
    }

    private func sorted(_ list: [ServerTitle]) -> [ServerTitle] {
        func by(_ value: (ServerTitle) -> Double) -> [ServerTitle] {
            let valued = list.enumerated().map { (at: $0.offset, title: $0.element, value: value($0.element)) }
            return valued.sorted { a, b in a.value == b.value ? a.at < b.at : descending == (a.value > b.value) }.map(\.title)
        }
        switch sort {
        case .title: return list.sorted { $0.name.localizedStandardCompare($1.name) == (descending ? .orderedDescending : .orderedAscending) }
        case .added: return by { Double($0.addedAt ?? 0) }
        case .year: return by { Double($0.year ?? 0) }
        case .rating: return by { $0.rating ?? 0 }
        case .runtime: return by { Double($0.runtimeMs ?? 0) }
        }
    }

    /// Collections by their own name, or by one of the titles in them (collection-search.ts).
    /// `members`: the item keys of those already asked about.
    public func shown(_ collections: [ServerCollection], members: [String: Set<String>], titles: [ServerTitle]) -> [ServerCollection] {
        let needle = needle
        let some = collections.filter { server == nil || $0.connectionId == server }
        guard !needle.isEmpty else { return some }
        let hits = Set(titles.filter { $0.name.localizedCaseInsensitiveContains(needle) }.flatMap(\.itemKeys))
        return some.filter { $0.name.localizedCaseInsensitiveContains(needle) || !(members[$0.id] ?? []).isDisjoint(with: hits) }
    }

    /// How many titles are of each genre, by name.
    public static func genres(_ titles: [ServerTitle]) -> [(name: String, count: Int)] {
        Dictionary(titles.flatMap { Set($0.genres) }.map { ($0, 1) }, uniquingKeysWith: +).sorted { $0.key.localizedStandardCompare($1.key) == .orderedAscending }.map { ($0.key, $0.value) }
    }
}

// MARK: What is this title? (identify-modal.tsx)

/// A title of TMDB's that an unknown one may be.
public struct TitleMatch: Hashable, Sendable, Identifiable {
    public var id: Int
    public var name: String
    public var year: Int?
    public var poster: String?
    public var overview: String
}

extension Browsing {
    public func matches(_ words: String, movie: Bool) async throws -> [TitleMatch] {
        let found = try await tmdb.get("search/\(movie ? "movie" : "tv")", ["query": words, "include_adult": "false"])
        return (found.array("results") ?? []).prefix(20).compactMap { r in
            guard let id = r["id"]?.looseInt else { return nil }
            return TitleMatch(id: id, name: r["title"]?.string ?? r["name"]?.string ?? "",
                              year: (r["release_date"]?.string ?? r["first_air_date"]?.string).flatMap { Int($0.prefix(4)) },
                              poster: r["poster_path"]?.content.map { tmdbImage($0, "w342") }, overview: r["overview"]?.string ?? "")
        }
    }

    /// The ids of the one picked.
    public func identity(_ m: TitleMatch, movie: Bool) async -> ServerIdentity {
        ServerIdentity(tmdbId: m.id, imdbId: await addonId(of: "tmdb:\(movie ? "movie" : "tv"):\(m.id)"))
    }

    /// A title's poster on TMDB, for one its server has none of.
    public func poster(of i: ServerIdentity, _ kind: ServerTitle.Kind) async -> String? {
        guard let id = i.tmdbId else { return nil }
        return (try? await tmdb.get("\(kind == .movie ? "movie" : "tv")/\(id)"))?.content("poster_path").map { tmdbImage($0, "w342") }
    }

    /// What to search for: a file's name without what stands behind the show's.
    public static func searchWords(_ title: String) -> String {
        var t = title
        for p in [#"(?i)\bs\d{1,2}[\s._-]*e\d{1,3}.*$"#, #"(?i)\b\d{1,2}x\d{1,3}.*$"#, #"(?i)\bseason[\s._-]*\d.*$"#] { t = t.replacingOccurrences(of: p, with: "", options: .regularExpression) }
        t = t.trimmingCharacters(in: .whitespaces)
        return t.isEmpty ? title : t
    }
}
