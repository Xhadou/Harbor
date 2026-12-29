import Foundation

// The installed addons' catalogues: which can be browsed (catalog-browse.ts), their pages, and
// the ones the profile pinned to a page (pinned-catalogs.ts).

/// One of an installed addon's catalogues that opens as a page or a row.
public struct AddonCatalogue: Hashable, Sendable, Identifiable {
    /// The addon's id, the type and the catalogue's own id: the Mac's name for it.
    public let key: String
    public let addonId: String
    public let addon: String
    public let logo: String?
    public let base: String
    public let type: String
    public let catalogId: String
    public let name: String
    /// The genres it can be narrowed to.
    public let genres: [String]
    /// What its genre filter is called: "genre" or "Genre".
    let genreExtra: String
    /// The extras it insists on, each with its first option.
    let required: [Extra]
    struct Extra: Hashable, Sendable { var name: String; var value: String }

    public var id: String { key }
    /// Its cards stand for several titles each.
    var isCollections: Bool { AddonCollections.isOne(type: type, id: catalogId, name: name) }

    /// Every catalogue of these addons that opens without being searched, in their order. The
    /// addons are descriptors as `AddonShelf.read()` gives them.
    public static func of(_ addons: [JSON.Object]) -> [AddonCatalogue] {
        addons.flatMap { a -> [AddonCatalogue] in
            guard let url = a.content("transportUrl"), let m = a.object("manifest"), let addonId = m.content("id") else { return [] }
            return (m.array("catalogs") ?? []).compactMap(\.object).compactMap { c in
                guard let type = c.content("type")?.nilIfBlank, let id = c.content("id")?.nilIfBlank, let name = c.content("name")?.nilIfBlank, type.lowercased() != "addon_catalog" else { return nil }
                let extras = (c.array("extra") ?? []).compactMap(\.object)
                let genre = extras.first { $0.content("name")?.lowercased() == "genre" }
                var required: [Extra] = []
                for e in extras where e.bool("isRequired") == true {
                    guard let n = e.content("name"), n != "search", let first = e.strings("options")?.first else { return nil }
                    required.append(Extra(name: n, value: first))
                }
                return AddonCatalogue(
                    key: "\(addonId)-\(type)-\(id)", addonId: addonId, addon: m.content("name") ?? addonId, logo: m.content("logo"), base: addonBase(url), type: type,
                    catalogId: id, name: name, genres: (genre?.strings("options") ?? []).filter { !$0.isEmpty }, genreExtra: genre?.content("name") ?? "genre", required: required)
            }
        }
    }

    /// The path a page is asked on, `skip` titles in.
    func path(genre: String?, skip: Int) -> String {
        var extras = required.filter { genre == nil || $0.name.lowercased() != "genre" }
        if let genre { extras.append(Extra(name: genreExtra, value: genre)) }
        let parts = extras.map { "\($0.name.queryEncoded)=\($0.value.queryEncoded)" } + (skip > 0 ? ["skip=\(skip)"] : [])
        return "catalog/\(type)/\(catalogId)" + (parts.isEmpty ? "" : "/" + parts.joined(separator: "&")) + ".json"
    }

    /// addons.ts `normalizeName`: "Popular Movies" and "popular" are one row.
    static func plainName(_ name: String) -> String {
        let words = name.lowercased().replacingOccurrences(of: "[^a-z0-9]+", with: " ", options: .regularExpression).split(separator: " ")
        return words.filter { !["movies", "movie", "series", "shows", "show", "tv"].contains($0) }.joined(separator: " ")
    }

    /// anime-rows.tsx `isAnimeRow`: by its type, its name, or what is in it.
    func isAnime(_ titles: [Meta]) -> Bool {
        if type == "anime" { return true }
        let words = name.lowercased().split { !$0.isLetter && !$0.isNumber && $0 != "_" }
        if words.contains(where: { ["anime", "mal", "anilist", "kitsu", "aniworld", "crunchyroll", "funimation"].contains($0) }) { return true }
        let sample = titles.prefix(6)
        return !sample.isEmpty && sample.filter { m in ["kitsu:", "mal:", "anilist:"].contains(where: m.id.startsWith) }.count * 2 >= sample.count
    }
}

/// A catalogue that can be searched, whichever way its manifest says so (search-addons.ts).
struct SearchableCatalogue: Hashable, Sendable {
    let addonId: String
    let addon: String
    let logo: String?
    let base: String
    let type: String
    let catalogId: String
    let isCollections: Bool

    static func of(_ addons: [JSON.Object]) -> [SearchableCatalogue] {
        addons.flatMap { a -> [SearchableCatalogue] in
            guard let url = a.content("transportUrl"), let m = a.object("manifest"), let addonId = m.content("id") else { return [] }
            return (m.array("catalogs") ?? []).compactMap(\.object).compactMap { c in
                guard let type = c.content("type")?.nilIfBlank, let id = c.content("id")?.nilIfBlank, type.lowercased() != "addon_catalog",
                      (c.array("extra") ?? []).contains(where: { $0["name"]?.text == "search" }) || c.strings("extraSupported")?.contains("search") == true else { return nil }
                return SearchableCatalogue(addonId: addonId, addon: m.content("name") ?? addonId, logo: m.content("logo"), base: addonBase(url), type: type, catalogId: id, isCollections: AddonCollections.isOne(type: type, id: id, name: c.content("name")))
            }
        }
    }

    func url(_ query: String) -> String { addonURL(base, "catalog/\(type)/\(catalogId)/search=\(query.queryEncoded).json") }
    /// AIOMetadata's own search is long; the others' answers are cut shorter.
    var isLong: Bool { ["com.aio.metadata", "aio-metadata"].contains(addonId.lowercased()) }
}

/// addon-url.ts `addonBaseUrl`: the address without its manifest. What follows a "?" stays: it
/// can be the addon's sign-in.
func addonBase(_ transportUrl: String) -> String {
    let url = transportUrl.substringBefore("#")
    var path = url.substringBefore("?")
    let query = url.dropFirst(path.count)
    while path.hasSuffix("/") { path.removeLast() }
    if path.lowercased().hasSuffix("/manifest.json") { path.removeLast("/manifest.json".count) }
    while path.hasSuffix("/") { path.removeLast() }
    return path + query
}

/// addon-url.ts `addonResourceUrl`: one of the addon's paths, before its query.
func addonURL(_ base: String, _ path: String) -> String {
    let front = base.substringBefore("?")
    return front + "/" + path + base.dropFirst(front.count)
}

/// Reads addon catalogues.
struct CatalogueClient: Sendable {
    let http: HTTPClient

    /// The titles; throws when the addon doesn't answer or says no.
    func titles(_ url: String) async throws -> [Meta] {
        let r: HTTPResponse
        do { r = try await http.send(HTTPRequest("GET", url, headers: ["Accept": "application/json"])) } catch is CancellationError { throw CancellationError() } catch { throw BrowseFailure.unreachable }
        guard r.ok, let o = r.json?.object else { throw BrowseFailure.refused(r.status) }
        return (o.array("metas") ?? []).compactMap(Meta.init(json:)).filter { !$0.id.isEmpty }
    }
}

/// A row's pages: the first says how long this addon's pages are.
actor CataloguePages {
    private let client: CatalogueClient
    private let catalogue: AddonCatalogue
    private let genre: String?
    private var size = 20

    init(client: CatalogueClient, catalogue: AddonCatalogue, genre: String? = nil) { self.client = client; self.catalogue = catalogue; self.genre = genre }

    func page(_ n: Int) async throws -> [Meta] {
        let got = try await client.titles(addonURL(catalogue.base, catalogue.path(genre: genre, skip: (n - 1) * size))).from(catalogue.base).collections(catalogue.isCollections)
        if n == 1, !got.isEmpty { size = got.count }
        return got
    }
}

extension Browsing {
    var catalogues: CatalogueClient { CatalogueClient(http: http) }

    /// An addon's catalogue as a row.
    public func row(of c: AddonCatalogue) -> RowSpec {
        let pages = CataloguePages(client: catalogues, catalogue: c)
        return RowSpec("addon:\(c.key)", c.name, addon: c.addon) { [gate, self] in await gate.allowed(shown(try await pages.page($0))) }
    }

    /// An addon's catalogue as a page of its own.
    public func grid(of c: AddonCatalogue, genre: String? = nil) -> TitleGrid {
        TitleGrid { [gate, self] _, before in await gate.allowed(shown(try await catalogues.titles(addonURL(c.base, c.path(genre: genre, skip: before))).from(c.base).collections(c.isCollections))) }
    }
}

/// The catalogues pinned to Home, Movies, Shows and Anime, on this Mac (`harbor.pinnedcatalogs.v1`,
/// in the Mac app's own shape). Twelve at most.
public struct PinnedCatalogues: Hashable, Sendable {
    public enum Section: String, CaseIterable, Sendable { case home, movies, shows, anime }
    public static let most = 12
    static let storeKey = "harbor.pinnedcatalogs.v1"

    /// As stored: what this version doesn't know is written back as it was.
    private var items: [JSON.Object]

    public init(_ store: Store) { items = ((store.string(Self.storeKey).flatMap { try? JSON(parsing: $0) })?.array ?? []).compactMap(\.object) }

    public func save(_ store: Store) { store.set(JSON.array(items.map(JSON.object)).serialized, for: Self.storeKey) }

    public var isFull: Bool { items.count >= Self.most }

    /// Where a catalogue is pinned; empty when it isn't.
    public func sections(_ id: String) -> Set<Section> { items.first { $0.content("id") == id }.map(Self.sections) ?? [] }

    private static func sections(_ o: JSON.Object) -> Set<Section> {
        if let list = o.strings("sections") { return Set(list.compactMap(Section.init)) }
        return [o.content("section").flatMap(Section.init) ?? .home]
    }

    /// Pins it to these pages, or takes it off with none. False when twelve are pinned already.
    @discardableResult
    public mutating func pin(_ c: AddonCatalogue, to sections: Set<Section>) -> Bool {
        let at = items.firstIndex { $0.content("id") == c.key }
        if sections.isEmpty { if let at { items.remove(at: at) }; return true }
        let list = JSON.array(Section.allCases.filter(sections.contains).map { .string($0.rawValue) })
        if let at { items[at] = items[at].setting([("sections", list)]); return true }
        if isFull { return false }
        items.append([
            "id": .string(c.key), "source": "catalog", "name": .string(c.name), "sections": list,
            "params": ["base": .string(c.base), "type": .string(c.type), "id": .string(c.catalogId)],
        ])
        return true
    }

    /// The pinned catalogues of a page as its rows, for `lead` and `own`.
    public func rows(_ section: Section, _ browsing: Browsing) -> [RowSpec] {
        items.compactMap { o in
            guard o.content("source") == "catalog", Self.sections(o).contains(section), let id = o.content("id"), let name = o.content("name"),
                  let p = o.object("params"), let base = p.content("base"), let type = p.content("type"), let cat = p.content("id") else { return nil }
            let c = AddonCatalogue(key: id, addonId: "", addon: "", logo: nil, base: base, type: type, catalogId: cat, name: name, genres: [], genreExtra: "genre", required: [])
            let pages = CataloguePages(client: browsing.catalogues, catalogue: c)
            return RowSpec("pinned:\(id)", name, own: true) { try await pages.page($0) }
        }
    }
}
