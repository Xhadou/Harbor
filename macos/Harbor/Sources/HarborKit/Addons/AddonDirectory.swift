import Foundation

/// One addon in the community's directory, stremio-addons.net.
public struct DirectoryAddon: Hashable, Sendable, Identifiable {
    public struct Category: Hashable, Sendable {
        public let name: String
        public let slug: String

        public init(name: String, slug: String) { self.name = name; self.slug = slug }

        init?(_ o: JSON.Object?) {
            guard let o, let slug = o.content("slug") else { return nil }
            self.init(name: o.content("name") ?? slug, slug: slug)
        }
    }

    public let id: String
    /// Its name in the directory's addresses; nil for one that only Stremio's own list has.
    public let slug: String?
    public let stars: Int
    /// Stars of the last day, in the rising list.
    public let recentStars: Int?
    public let categories: [Category]
    public let created: Date?
    public let documentation: String?
    /// As Stremio describes an addon, ready to install.
    public let descriptor: JSON.Object

    public var url: String { AddonManager.urlOf(descriptor) ?? "" }
    public var manifestId: String? { AddonManager.idOf(descriptor) }
    public var name: String { AddonManager.nameOf(descriptor) }
    public var description: String { descriptor.object("manifest")?.text("description") ?? "" }
    public var background: String? { descriptor.object("manifest")?.content("background") }

    init?(_ o: JSON.Object) {
        guard let url = o.content("manifestUrl"), let manifest = o.object("manifest"), let d = AddonManager.descriptor(url: url, manifest: manifest) else { return nil }
        slug = o.content("slug")
        id = o.content("uuid") ?? slug ?? url
        stars = o.int("stars") ?? 0
        recentStars = o.int("recentStars")
        categories = (o.array("categories") ?? []).compactMap { Category($0.object) }
        created = o.text("createdAt").flatMap(Self.date)
        documentation = o.text("documentation").map(\.trimmed).flatMap { $0.isEmpty ? nil : $0 }
        descriptor = d
    }

    /// One of Stremio's own lists: no stars, no category.
    init(catalogue a: CatalogAddon) {
        (id, slug, stars, recentStars, categories, created, documentation) = (a.id, nil, 0, nil, [], nil, nil)
        descriptor = a.descriptor
    }

    /// One a profile has, or one behind a link: the directory may not know it.
    public init(descriptor d: JSON.Object) {
        (id, slug, stars, recentStars, categories, created, documentation) = (AddonManager.urlOf(d) ?? "", nil, 0, nil, [], nil, nil)
        descriptor = d
    }

    private static func date(_ s: String) -> Date? {
        (try? Date(s, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true))) ?? (try? Date(s, strategy: .iso8601))
    }

    public func isNew(now: Date) -> Bool { created.map { now.timeIntervalSince($0) < 14 * 86400 } ?? false }

    private static let adult = JSRegex(#"porn|onlyfans|hentai|\bxxx\b|\bnsfw\b|\badult\b|camgirl|\bsex\b"#, "i")

    public var isAdult: Bool {
        let m = descriptor.object("manifest")
        return m?.object("behaviorHints")?.bool("adult") == true || m?.bool("adult") == true
            || categories.contains { Self.adult.test($0.slug) || Self.adult.test($0.name) }
            || (m?.strings("types") ?? []).contains(where: Self.adult.test) || Self.adult.test(name) || AddonManager.isAdult(descriptor)
    }

    /// It finds streams for films or for shows, whether it says so for the one resource or for all of them.
    public var findsFilms: Bool {
        let m = descriptor.object("manifest"), all = m?.strings("types") ?? []
        return (m?.array("resources") ?? []).contains { r in
            guard r.string ?? r.object?.text("name") == "stream" else { return false }
            let types = r.object?.strings("types") ?? []
            return !Set(types.isEmpty ? all : types).isDisjoint(with: ["movie", "series"])
        }
    }

    public func says(_ words: String) -> Bool {
        let words = words.lowercased()
        return [name, description, slug ?? id].contains { $0.lowercased().contains(words) }
    }
}

/// The directory's public lists, kept for an hour and shown from what is kept for a week while they
/// are read again (providers/stremio-addons.ts). Stremio's own lists stand in when it can't be reached.
public actor AddonDirectory {
    public enum Order: String, Sendable { case top, new }

    public struct Page: Sendable {
        public let addons: [DirectoryAddon]
        public let more: Bool
        /// The directory answered; otherwise these are Stremio's own.
        public var reached = true
    }

    public static let site = "https://stremio-addons.net"
    private static let api = "\(site)/api/v0"
    private static let fresh = 3600.0, week = 7 * 86400.0

    private let http: HTTPClient
    private let store: Store?
    private let now: @Sendable () -> Date
    private var kept: [String: (at: Date, body: JSON)] = [:]
    private var reading: [String: Task<JSON, Error>] = [:]
    private var own: (at: Date, addons: [DirectoryAddon])?
    private var byManifest: (at: Date, all: [String: DirectoryAddon])?

    public init(http: HTTPClient, store: Store?, now: @escaping @Sendable () -> Date = { Date() }) {
        self.http = http; self.store = store; self.now = now
    }

    public static func page(of slug: String) -> String { "\(site)/addons/\(slug.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_.~"))) ?? slug)" }
    public static func rating(of slug: String) -> String { page(of: slug) + "#rate" }

    // MARK: Lists

    /// One page of the directory; Stremio's own addons follow its last.
    public func list(_ order: Order, page: Int = 1, limit: Int = 50, search: String = "", category: String? = nil, adult: Bool = false) async -> Page {
        var q = [("page", "\(page)"), ("limit", "\(limit)")]
        if !search.isEmpty { q.append(("search", search)) }
        if !adult, category != "nsfw" { q.append(("nsfw", "exclude")) }
        q += [("sort_by", order == .top ? "stars" : "createdAt"), ("order", "desc")]
        var query = Self.encoded(q)
        // The directory's category names hold their spaces as "+" already.
        if let category { query += "&category=" + category }
        let allowed = { (a: DirectoryAddon) in adult || !a.isAdult }
        guard let body = try? await read("/addons?\(query)"), let found = Self.addons(body) else {
            let all = await stremios().filter { allowed($0) && (search.isEmpty || $0.says(search)) && category == nil }
            let start = min(all.count, (page - 1) * limit)
            return Page(addons: Array(all[start...].prefix(limit)), more: start + limit < all.count, reached: false)
        }
        let more = body["pagination"]?.object?.bool("hasNextPage") ?? false
        guard !more, category == nil else { return Page(addons: found.filter(allowed), more: more) }
        let ids = Set(found.compactMap(\.manifestId))
        let rest = await stremios().filter { a in allowed(a) && !ids.contains(a.manifestId ?? "") && (search.isEmpty || a.says(search)) }
        return Page(addons: found.filter(allowed) + rest, more: false)
    }

    /// The best-starred that find films or shows, for whoever has none yet. Empty where nobody can say.
    public func sources(besides own: Set<String>, most: Int = 6) async -> [DirectoryAddon] {
        Array(await list(.top).addons.filter { $0.findsFilms && !$0.isAdult && !own.contains($0.manifestId ?? "") }.prefix(most))
    }

    public func rising(adult: Bool = false) async -> [DirectoryAddon] {
        (((try? await read("/rising")).flatMap(Self.addons)) ?? []).filter { adult || !$0.isAdult }
    }

    /// With its documentation.
    public func detail(_ slug: String) async -> DirectoryAddon? {
        let name = slug.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_.~"))) ?? slug
        return (try? await read("/addons/\(name)"))?.object.flatMap(DirectoryAddon.init)
    }

    public func categories() async -> [DirectoryAddon.Category] {
        let found = ((try? await read("/categories"))?.object?.array("categories") ?? []).compactMap { DirectoryAddon.Category($0.object) }
        return found.isEmpty ? Self.known : found
    }

    public static let known = [
        "anime", "asian drama", "bollywood", "debrid support", "http streams", "live tv", "metadata", "misc", "movies", "music", "nsfw", "radios",
        "subtitles", "torrents", "tv shows", "usenet",
    ].map { DirectoryAddon.Category(name: $0, slug: $0.replacing(" ", with: "+")) }

    /// The directory by the addons' own ids: the stars and pages of the ones a profile has.
    public func index() async -> [String: DirectoryAddon] {
        if let i = byManifest, now().timeIntervalSince(i.at) < Self.fresh { return i.all }
        var all: [String: DirectoryAddon] = [:]
        for page in 1...6 {
            let p = await list(.top, page: page, limit: 100, adult: true)
            for a in p.addons where a.slug != nil { if let id = a.manifestId, all[id] == nil { all[id] = a } }
            if !p.more { break }
        }
        if !all.isEmpty { byManifest = (now(), all) }
        return all
    }

    private func stremios() async -> [DirectoryAddon] {
        if let own, now().timeIntervalSince(own.at) < Self.fresh { return own.addons }
        let http = http
        let found = await AddonCatalog.fetch { url in
            let r = try await http.send(HTTPRequest("GET", url))
            guard (200..<300).contains(r.status) else { throw Unreachable() }
            return r.text
        }
        guard case .loaded(let list) = found else { return own?.addons ?? [] }
        own = (now(), list.map(DirectoryAddon.init(catalogue:)))
        return own?.addons ?? []
    }

    // MARK: Reading

    private static func addons(_ body: JSON) -> [DirectoryAddon]? { body.object?.array("addons")?.compactMap { $0.object.flatMap(DirectoryAddon.init) } }

    private static func encoded(_ q: [(String, String)]) -> String {
        q.map { "\($0)=" + ($1.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(.init(charactersIn: "-_.~"))) ?? $1) }.joined(separator: "&")
    }

    private func read(_ path: String) async throws -> JSON {
        if kept[path] == nil, let s = store?.string(path), let o = (try? JSON(parsing: s))?.object, let at = o.double("at"), let body = o["body"] {
            kept[path] = (Date(timeIntervalSince1970: at), body)
        }
        if let k = kept[path], now().timeIntervalSince(k.at) < Self.week {
            if now().timeIntervalSince(k.at) > Self.fresh { _ = ask(path) }
            return k.body
        }
        return try await ask(path).value
    }

    private func ask(_ path: String) -> Task<JSON, Error> {
        if let t = reading[path] { return t }
        let http = http
        let t = Task {
            defer { reading[path] = nil }
            let r = try await http.send(HTTPRequest("GET", Self.api + path))
            guard (200..<300).contains(r.status), let body = r.json, body.object != nil else { throw Unreachable() }
            let at = now()
            kept[path] = (at, body)
            store?.set(JSON.object(["at": JSON(at.timeIntervalSince1970), "body": body]).serialized, for: path)
            return body
        }
        reading[path] = t
        return t
    }
}

/// Which addons gained stars between this Mac's visits, for the days the directory has no rising list
/// (stremio-addons-velocity.ts).
public enum StarHistory {
    public struct Mover: Hashable, Sendable {
        public let addon: DirectoryAddon
        public let gained: Int
        public let days: Int
    }

    private static let key = "stars"

    /// Notes today's stars, twice a day at most, and tells who rose since the first of the last 14 notes.
    public static func movers(_ all: [String: DirectoryAddon], store: Store, now: Date, limit: Int = 80) -> [Mover] {
        var notes = (store.string(key).flatMap { try? JSON(parsing: $0) }?.array ?? []).compactMap(\.object)
        if !all.isEmpty, notes.last.map({ now.timeIntervalSince1970 - ($0.double("at") ?? 0) > 43200 }) ?? true {
            var stars = JSON.Object()
            for a in all.values { stars[a.id] = JSON(a.stars) }
            notes = Array((notes + [["at": JSON(now.timeIntervalSince1970), "stars": .object(stars)]]).suffix(14))
            store.set(JSON.array(notes.map(JSON.object)).serialized, for: key)
        }
        guard notes.count > 1, let first = notes.first, let before = first.object("stars") else { return [] }
        let days = max(1, Int(((now.timeIntervalSince1970 - (first.double("at") ?? 0)) / 86400).rounded()))
        return all.values.compactMap { a in before.int(a.id).map { Mover(addon: a, gained: a.stars - $0, days: days) } }
            .filter { $0.gained >= 5 }.sorted { ($1.gained, $0.addon.name) < ($0.gained, $1.addon.name) }.prefix(limit).map { $0 }
    }
}
