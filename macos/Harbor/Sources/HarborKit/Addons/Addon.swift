import Foundation

/// One of an addon's catalogs. `browsable`: it opens with no extra it insists on (a search or a
/// list of ids), so it can be a row. `genres`: the genre filter it takes, if any.
public struct Catalog: Hashable, Sendable {
    public let type: String
    public let id: String
    public let name: String
    public let genres: [String]
    public let browsable: Bool

    public init(type: String, id: String, name: String, genres: [String], browsable: Bool) {
        self.type = type
        self.id = id
        self.name = name
        self.genres = genres
        self.browsable = browsable
    }
}

public struct Addon: Hashable, Sendable {
    public struct Resource: Hashable, Sendable {
        public let name: String
        public let types: [String]?
        public let prefixes: [String]?

        public init(name: String, types: [String]?, prefixes: [String]?) {
            self.name = name
            self.types = types
            self.prefixes = prefixes
        }
    }

    /// Its address without the manifest; what follows a "?" stays (`addonBase`), so a path is put to it with `addonURL`.
    public let base: String
    public let name: String
    let resources: [Resource]
    public let catalogs: [Catalog]
    /// The manifest's id ("com.linvo.cinemeta"); empty when it gave none. Ranking tells addons apart by it.
    public let id: String

    public init(base: String, name: String, resources: [Resource], catalogs: [Catalog] = [], id: String = "") {
        self.base = base
        self.name = name
        self.resources = resources
        self.catalogs = catalogs
        self.id = id
    }

    public func has(_ resource: String) -> Bool { resources.contains { $0.name.sameUnits(resource) } }
    var resourceNames: Set<String> { Set(resources.map(\.name)) }

    /// It brings what a TMDB key would (addons.ts `hasTmdbProviderAddon`).
    public var bringsTmdb: Bool {
        let id = id.lowercased()
        return id == "com.aio.metadata" || id == "com.stremio.streaming-catalogs" || id.contains("tmdb") || name.lowercased().contains("tmdb")
    }

    public func serves(_ resource: String, type: String, id: String) -> Bool {
        resources.contains { r in
            r.name.sameUnits(resource)
                && (r.types == nil || r.types!.contains { $0.sameUnits(type) })
                // None named is any.
                && ((r.prefixes ?? []).isEmpty || r.prefixes!.contains { id.startsWith($0) })
        }
    }
}

/// A value Kotlin's `jsonPrimitive`/`jsonArray`/`jsonObject` refused: the descriptor is unreadable.
private struct Unreadable: Error {}

private extension JSON {
    /// `jsonPrimitive.content`: a null is the word "null", a list or an object is refused.
    func primitiveContent() throws -> String {
        if case .null = self { return "null" }
        guard let t = text else { throw Unreadable() }
        return t
    }

    /// `jsonPrimitive.contentOrNull`.
    func primitiveContentOrNull() throws -> String? {
        switch self {
        case .null: nil
        case .array, .object: throw Unreadable()
        default: text
        }
    }

    func list() throws -> [JSON] {
        guard let a = array else { throw Unreadable() }
        return a
    }

    func dictionary() throws -> JSON.Object {
        guard let o = object else { throw Unreadable() }
        return o
    }
}

private func strings(_ j: JSON?) throws -> [String]? {
    try j.map { try $0.list().map { try $0.primitiveContent() } }
}

/// The Stremio protocol's pure parts: what an addon says of itself and the paths it is asked on.
public enum Stremio {
    /// An installed addon as the app asks it for titles, sources and subtitles; nil when its
    /// descriptor can't be read. A catalog that can't be read is left out and the addon stays.
    public static func addonOf(_ o: JSON.Object) -> Addon? {
        try? readAddon(o)
    }

    private static func readAddon(_ o: JSON.Object) throws -> Addon {
        guard let u = o["transportUrl"], let mj = o["manifest"] else { throw Unreadable() }
        let url = try u.primitiveContent()
        let m = try mj.dictionary()
        let topTypes = try strings(m["types"])
        let topPrefixes = try strings(m["idPrefixes"])
        guard let rj = m["resources"] else { throw Unreadable() }
        let resources: [Addon.Resource] = try rj.list().map { r in
            switch r {
            case .object(let ro):
                guard let n = ro["name"] else { throw Unreadable() }
                return Addon.Resource(
                    name: try n.primitiveContent(),
                    types: try strings(ro["types"]) ?? topTypes,
                    prefixes: try strings(ro["idPrefixes"]) ?? topPrefixes
                )
            case .array:
                throw Unreadable()
            default:
                return Addon.Resource(name: try r.primitiveContent(), types: topTypes, prefixes: topPrefixes)
            }
        }
        let catalogs = try (m["catalogs"]?.list() ?? []).compactMap { c in try? readCatalog(c) }
        return Addon(
            base: addonBase(url),
            name: try m["name"]?.primitiveContentOrNull() ?? "Addon",
            resources: resources,
            catalogs: catalogs,
            id: (try? m["id"]?.primitiveContentOrNull()) ?? ""
        )
    }

    private static func readCatalog(_ c: JSON) throws -> Catalog {
        let co = try c.dictionary()
        let extra = try (co["extra"]?.list() ?? []).map { try $0.dictionary() }
        var required = 0
        for e in extra {
            let isRequired = try e["isRequired"]?.primitiveContentOrNull().flatMap { JSON.string($0).looseBool } == true
            if isRequired {
                _ = try e["name"]?.primitiveContentOrNull()
                required += 1
            }
        }
        for r in try co["extraRequired"]?.list() ?? [] {
            _ = try r.primitiveContentOrNull()
            required += 1
        }
        var genre: JSON.Object?
        for e in extra {
            if try e["name"]?.primitiveContentOrNull() == "genre" { genre = e; break }
        }
        guard let t = co["type"], let i = co["id"] else { throw Unreadable() }
        return Catalog(
            type: try t.primitiveContent(), id: try i.primitiveContent(),
            name: try co["name"]?.primitiveContentOrNull() ?? "",
            genres: try (genre?["options"]?.list() ?? []).compactMap { try $0.primitiveContentOrNull() },
            browsable: required == 0
        )
    }

    /// A catalog's path with its extras, as addons expect them ("top/genre=Sci-Fi&skip=50").
    public static func catalogPath(_ id: String, genre: String? = nil, skip: Int = 0) -> String {
        var extras: [String] = []
        if let genre { extras.append("genre=" + genre.formURLEncoded.replacingOccurrences(of: "+", with: "%20")) }
        if skip > 0 { extras.append("skip=\(skip)") }
        return extras.isEmpty ? id : id + "/" + extras.joined(separator: "&")
    }

    /// Where a title's meta is asked, in order: the installed addons that serve it, anime-kitsu for
    /// a Kitsu id, then Cinemeta.
    /// `strict` leaves the built-in ones out: only what is installed answers. `cinemeta` is where the
    /// profile wants that one asked (`cinemetaEnabled`): ahead of the others, or after them all.
    public static func metaBases(_ addons: [Addon], type: String, id: String, strict: Bool = false, cinemeta wanted: Bool? = nil) -> [String] {
        var installed = addons.filter { $0.serves("meta", type: type, id: id) }.map(\.base)
        if let wanted, !strict, id.startsWith("tt") {
            installed.removeAll { $0 == cinemeta }
            return wanted ? [cinemeta] + installed : installed + [cinemeta]
        }
        return strict ? installed : installed + (id.startsWith("kitsu:") ? [Anime.kitsuMeta] : []) + [cinemeta]
    }

    /// The Cinemeta search that finds a library id's title by name, for ids like `tmdb:movie:123`
    /// that no addon serves; nil when the id isn't one or the name is blank.
    public static func nameSearchPath(id: String, name: String) -> String? {
        guard id.startsWith("tmdb:"), !name.isBlank else { return nil }
        return "top/search=" + name.formURLEncoded.replacingOccurrences(of: "+", with: "%20")
    }

    public static let cinemeta = "https://v3-cinemeta.strem.io"
}
