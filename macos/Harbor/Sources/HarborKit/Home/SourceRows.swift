import Foundation

// Rows of folders on Home, brought as a file or from an address (lib/custom-sources.ts): each
// folder opens a list of TMDB or Trakt, an addon's catalogue, or several of them. They live in the
// `home` document; what this app doesn't know of them stays as it was.

public struct SourceFolder: Hashable, Sendable, Identifiable {
    /// One of the lists a folder opens.
    public enum List: Hashable, Sendable {
        case catalogue(addon: String, type: String, id: String)
        case tmdb(kind: String, params: [String: String])
        case films(series: Int)
        case trakt(list: String)
        /// A list of a kind this app can't read.
        case unknown
        public var needsKey: Bool { switch self { case .tmdb, .films: true; default: false } }
    }
    public struct Source: Hashable, Sendable, Identifiable {
        public let id: String
        /// Nil for one without a name of its own.
        public let title: String?
        public let list: List
    }

    private let o: JSON.Object
    public let id: String
    public var title: String { o.content("title") ?? "" }
    public var cover: String? { o.content("coverImageUrl") }
    /// Moves while the folder is pointed at.
    public var moving: String? { o.content("focusGifUrl") }
    public var isPoster: Bool { o.content("tileShape") == "POSTER" }
    public var isGrid: Bool { o.content("layout") == "GRID" }
    public var hidesTitle: Bool { o.bool("hideTitle") ?? false }

    /// TMDB's and Trakt's before the addons', as the released app has them.
    public var sources: [Source] {
        (o.array("sources") ?? []).enumerated().map { i, s in Source(id: "native-\(i)", title: s["title"]?.content, list: Self.list(s.object ?? JSON.Object())) }
            + (o.array("catalogSources") ?? []).enumerated().map { i, s in
                Source(id: "catalog-\(i)", title: s["catalogId"]?.content, list: .catalogue(addon: s["addonId"].text ?? "", type: s["type"].text ?? "", id: s["catalogId"].text ?? ""))
            }
    }

    /// Only one that can be used whole is taken: `isValidSourceRow`.
    init?(_ j: JSON) {
        guard let o = j.object, let id = o["id"]?.string, o["title"]?.string != nil, let shape = o["tileShape"]?.string, shape == "LANDSCAPE" || shape == "POSTER" else { return nil }
        let own = o.array("catalogSources") ?? [], native = o.array("sources") ?? []
        guard !own.isEmpty || !native.isEmpty, own.allSatisfy({ s in ["addonId", "type", "catalogId"].allSatisfy { s[$0]?.string != nil } }),
              native.allSatisfy({ s in ["provider", "mediaType"].allSatisfy { s[$0]?.string != nil } }) else { return nil }
        self.o = o; self.id = id
    }

    private static func list(_ s: JSON.Object) -> List {
        switch s.content("provider") {
        case "tmdb":
            let number = s["tmdbId"]?.text?.toInt
            switch s.content("tmdbSourceType") {
            case "COLLECTION": return number.map { .films(series: $0) } ?? .unknown
            case "DISCOVER", "COMPANY": return .tmdb(kind: s.content("mediaType")?.lowercased() == "tv" ? "tv" : "movie", params: params(s))
            default: return .unknown
            }
        case "trakt": return s.content("traktListId").map { .trakt(list: $0) } ?? .unknown
        default: return .unknown
        }
    }

    /// The question TMDB is asked (`tmdbSourceParams`), without its page.
    static func params(_ s: JSON.Object) -> [String: String] {
        var out: [String: String] = [:]
        out["sort_by"] = s.content("sortBy")
        for (k, v) in s.object("filters") ?? JSON.Object() {
            guard let value = v.text else { continue }
            switch k {
            case "year": out[s.content("mediaType") == "TV" ? "first_air_date_year" : "primary_release_year"] = value
            case "voteCountGte": out["vote_count.gte"] = value
            case "voteAverageGte": out["vote_average.gte"] = value
            default: out[k.reduce(into: "") { $0 += $1.isASCII && $1.isUppercase ? "_\($1.lowercased())" : String($1) }] = value
            }
        }
        if s.content("tmdbSourceType") == "COMPANY", let company = s.content("tmdbId") { out["with_companies"] = company }
        return out
    }
}

public struct SourceRow: Hashable, Sendable, Identifiable {
    fileprivate let o: JSON.Object
    public let id: String
    public let title: String
    public let folders: [SourceFolder]
    /// Its row in the arrangement of Home.
    public var key: String { "source-\(id)" }

    init?(_ j: JSON) {
        guard let o = j.object, let id = o["id"]?.string, let title = o["title"]?.string, let list = o.array("folders"), !list.isEmpty else { return nil }
        let folders = list.compactMap(SourceFolder.init)
        guard folders.count == list.count else { return nil }
        var seen = Set<String>()
        self.o = o; self.id = id; self.title = title; self.folders = folders.filter { seen.insert($0.id).inserted }
    }

    /// The rows in a file: one, or a list of them. Empty when none can be used.
    public static func read(_ text: String) -> [SourceRow] {
        guard let j = try? JSON(parsing: text) else { return [] }
        return (j.array ?? [j]).compactMap(SourceRow.init)
    }

    public static func all(_ home: JSON.Object?) -> [SourceRow] {
        var seen = Set<String>()
        return (home?.array("customSources") ?? []).compactMap(SourceRow.init).filter { seen.insert($0.id).inserted }
    }
}

extension HomeArrangement {
    /// New ones at the end; one brought again takes the place of what it was.
    public static func add(_ doc: JSON.Object, _ rows: [SourceRow]) -> JSON.Object {
        var list = doc.array("customSources") ?? []
        for r in rows {
            if let i = list.firstIndex(where: { $0["id"]?.string == r.id }) { list[i] = .object(r.o) } else { list.append(.object(r.o)) }
        }
        return doc.setting([("customSources", .array(list))])
    }

    public static func remove(_ doc: JSON.Object, source id: String) -> JSON.Object {
        doc.setting([("customSources", .array((doc.array("customSources") ?? []).filter { $0["id"]?.string != id }))])
    }

    /// A folder's pictures and the way its page is laid out; blank takes a picture off.
    public static func dress(_ doc: JSON.Object, source: String, folder: String, cover: String?, moving: String?, grid: Bool) -> JSON.Object {
        change(doc, source, folder) { $0.setting([("coverImageUrl", cover?.nilIfBlank.map { .string($0.trimmed) } ?? .null), ("focusGifUrl", moving?.nilIfBlank.map { .string($0.trimmed) } ?? .null), ("layout", grid ? "GRID" : "CLASSIC")]) }
    }

    public static func lay(_ doc: JSON.Object, source: String, folder: String, grid: Bool) -> JSON.Object {
        change(doc, source, folder) { $0.setting([("layout", grid ? "GRID" : "CLASSIC")]) }
    }

    private static func change(_ doc: JSON.Object, _ source: String, _ folder: String, _ edit: (JSON.Object) -> JSON.Object) -> JSON.Object {
        let list = (doc.array("customSources") ?? []).map { r -> JSON in
            guard var o = r.object, o["id"]?.string == source, let folders = o.array("folders") else { return r }
            o["folders"] = .array(folders.map { f in f["id"]?.string == folder ? f.object.map { .object(edit($0)) } ?? f : f })
            return .object(o)
        }
        return doc.setting([("customSources", .array(list))])
    }
}

extension Browsing {
    /// The titles of one of a folder's lists; nil where its addon isn't installed. `addons` are
    /// descriptors as `AddonShelf.read()` gives them.
    public func grid(of s: SourceFolder.Source, addons: [JSON.Object], trackers: Trackers, profile: String) -> TitleGrid? {
        // The released app stops at the fortieth page.
        let last = 40
        switch s.list {
        case .catalogue(let addon, let type, let id):
            guard let c = AddonCatalogue.of(addons, addon: addon, type: type, id: id) else { return nil }
            return grid(of: c)
        case .tmdb(let kind, let params):
            guard tmdb.hasKey else { return TitleGrid { _, _ in throw BrowseFailure.noKey } }
            return TitleGrid { [gate, tmdb] page, _ in page > last ? [] : await gate.allowed(try await tmdb.discover(kind, params, page: page).cards) }
        case .films(let series):
            guard tmdb.hasKey else { return TitleGrid { _, _ in throw BrowseFailure.noKey } }
            return TitleGrid { [gate, tmdb] page, _ in
                if page > 1 { return [] }
                let path = "collection/\(series)"
                return await gate.allowed(try await tmdb.read(try await tmdb.get(path)["parts"]?.array ?? [], path: path, kind: { _ in "movie" }, params: [:], list: "parts").cards)
            }
        case .trakt(let list):
            return TitleGrid { [gate] page, _ in
                if page > last { return [] }
                return await gate.allowed(try await trackers.traktList(profile, "/lists/\(list.queryEncoded)/items?page=\(page)&limit=20").compactMap { r in
                    let film = r["type"].content == "movie"
                    return film || r["type"].content == "show" ? TrackerLists.traktTitle(r, movie: film, date: "listed_at")?.meta : nil
                })
            }
        case .unknown: return TitleGrid { _, _ in [] }
        }
    }
}

extension AddonCatalogue {
    /// One catalogue by its addon. A file may name one the manifest leaves out: it is asked for all the same.
    static func of(_ addons: [JSON.Object], addon: String, type: String, id: String) -> AddonCatalogue? {
        guard let a = addons.first(where: { $0.object("manifest")?.content("id") == addon }), let url = a.content("transportUrl") else { return nil }
        return of([a]).first { $0.type == type && $0.catalogId == id }
            ?? AddonCatalogue(key: "\(addon)-\(type)-\(id)", addonId: addon, addon: a.object("manifest")?.content("name") ?? addon, logo: nil, base: addonBase(url), type: type,
                              catalogId: id, name: id, genres: [], genreExtra: "genre", required: [])
    }
}
