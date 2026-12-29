import Foundation

// "My Groups" of My Library: lists of MDBList and Trakt kept together under a name and a picture (library-groups.ts).
// They live in the profile's settings; what this app doesn't know of a group stays as it was.

public struct GroupList: Hashable, Sendable, Identifiable {
    public let id: String
    public var name: String
    public var address: GroupAddress
    public init(id: String = UUID().uuidString.lowercased(), name: String, address: GroupAddress) { self.id = id; self.name = name; self.address = address }
}

/// Where a list is, on one of the two sites.
public struct GroupAddress: Hashable, Sendable {
    public enum Site: String, Sendable { case mdblist = "MDBList", trakt = "Trakt" }
    public let site: Site
    /// "users/ann/lists/best", each part safe in an address.
    public let path: String
    public var url: String { "https://\(site == .trakt ? "trakt.tv" : "mdblist.com")/\(path)" }
    /// The list's own last part, for one given no name.
    public var tail: String { path.split(on: "/").last?.removingPercentEncoding ?? path }

    public init?(_ typed: String) {
        guard let u = URLComponents(string: typed.trimmed), u.scheme?.lowercased() == "https", u.user == nil, u.password == nil, u.port == nil, let host = u.host?.lowercased() else { return nil }
        let parts = u.path.split(separator: "/").map(String.init)
        guard parts.allSatisfy({ $0 != "." && $0 != ".." && $0.wholeMatch(of: /[\p{L}\p{M}\p{N}._~\-]+/) != nil }) else { return nil }
        func number(_ s: String) -> Bool { s.wholeMatch(of: /[0-9]+/) != nil }
        switch host {
        case "mdblist.com", "www.mdblist.com":
            guard parts.first == "lists", parts.count == 3 || parts.count == 2 && number(parts[1]) else { return nil }
            site = .mdblist
        case "trakt.tv", "www.trakt.tv", "app.trakt.tv":
            guard parts.count == 4 && parts[0] == "users" && parts[2] == "lists" || parts.count == 2 && parts[0] == "lists" && number(parts[1]) else { return nil }
            site = .trakt
        default: return nil
        }
        path = parts.map(\.queryEncoded).joined(separator: "/")
    }
}

public struct ListGroup: Hashable, Sendable, Identifiable {
    public static let most = 100
    private var o: JSON.Object
    public let id: String
    /// An address, or a picture of the viewer's own as a data address.
    public var image: String? { didSet { o["image"] = image.map(JSON.string) } }

    public init(name: String) { id = UUID().uuidString.lowercased(); o = ["id": .string(id), "name": .string(String(name.trimmed.prefix(Self.most))), "lists": []] }

    init?(_ j: JSON) {
        guard let o = j.object, let id = o["id"]?.text, !id.isEmpty, o.content("name") != nil else { return nil }
        self.o = o; self.id = id
        image = o.content("image").flatMap { Self.fits(image: $0) ? $0.nilIfBlank : nil }
    }

    public var name: String { get { String((o.content("name") ?? "").trimmed.prefix(Self.most)) } set { o["name"] = .string(String(newValue.trimmed.prefix(Self.most))) } }
    public var onHome: Bool { get { o.bool("pinnedToHome") ?? false } set { o["pinnedToHome"] = .bool(newValue) } }
    public var hidesName: Bool { get { o.bool("hideHomeTitle") ?? false } set { o["hideHomeTitle"] = .bool(newValue) } }
    public var section: String? { get { o.content("homeSectionId") } set { o["homeSectionId"] = newValue.map(JSON.string) } }

    public var lists: [GroupList] {
        get {
            var seen = Set<String>()
            return (o.array("lists") ?? []).compactMap { l in
                guard let id = l["id"]?.text, let name = l["name"]?.content, let a = l["url"]?.text.flatMap(GroupAddress.init), seen.insert(id).inserted else { return nil }
                return GroupList(id: id, name: String(name.trimmed.prefix(Self.most)), address: a)
            }
        }
        set { o["lists"] = .array(newValue.map { ["id": .string($0.id), "name": .string($0.name), "url": .string($0.address.url)] }) }
    }

    public var stored: JSON { .object(o) }

    public static func fits(image: String) -> Bool {
        if image.isEmpty { return true }
        if let kind = ["png", "jpeg", "webp"].map({ "data:image/\($0);base64," }).first(where: image.hasPrefix) {
            // A pattern over half a megabyte takes far longer than looking at each letter.
            let data = image.utf8.dropFirst(kind.utf8.count)
            return !data.isEmpty && image.utf8.count < 500_000 && data.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 43 || $0 == 47 || $0 == 61 }
        }
        guard let u = URLComponents(string: image) else { return false }
        return u.scheme == "https" && u.user == nil && u.password == nil && u.host?.isEmpty == false
    }

    public static func all(_ settings: JSON.Object?) -> [ListGroup] {
        var seen = Set<String>()
        return (settings?.array("libraryGroups") ?? []).compactMap(ListGroup.init).filter { seen.insert($0.id).inserted }
    }
}

/// A row of groups on Home, beside the usual one.
public struct GroupSection: Hashable, Sendable, Identifiable {
    public let id: String
    public var name: String
    public init(id: String = UUID().uuidString.lowercased(), name: String) { self.id = id; self.name = String(name.trimmed.prefix(ListGroup.most)) }
    public var stored: JSON { ["id": .string(id), "name": .string(name)] }
    /// Its row in the arrangement of Home.
    public var key: String { "library-groups:\(id)" }

    public static func all(_ settings: JSON.Object?) -> [GroupSection] {
        var seen = Set<String>()
        return (settings?.array("libraryGroupSections") ?? []).compactMap { s in
            guard let id = s["id"]?.content, let name = s["name"]?.content, seen.insert(id).inserted else { return nil }
            return GroupSection(id: id, name: name)
        }
    }
}

/// The groups on Home, by the released app's row keys: those of no section first (libraryGroupHomeRows).
public func groupRows(_ settings: JSON.Object?) -> [(key: String, name: String?, groups: [ListGroup])] {
    let groups = ListGroup.all(settings).filter(\.onHome), sections = GroupSection.all(settings), known = Set(sections.map(\.id))
    return ([("library-groups", nil, groups.filter { $0.section.map { !known.contains($0) } ?? true })]
        + sections.map { s in (s.key, s.name, groups.filter { $0.section == s.id }) }).filter { !$0.2.isEmpty }
}

public struct GroupFailure: Error, Hashable, Sendable { public let words: String }

/// Reads the lists of groups, a hundred titles at a time (group-list-page.ts).
public actor GroupLists {
    public struct Page: Hashable, Sendable {
        public var titles: [Meta]
        /// What the next page is asked for with; nil at the end.
        public var next: String?
    }
    private let http: HTTPClient, trackers: Trackers, profile: String, key: String?
    private let now: @Sendable () -> Int
    private var kept: [String: (at: Int, page: Page)] = [:]

    public init(http: HTTPClient, trackers: Trackers, profile: String, mdblistKey: String?, now: @escaping @Sendable () -> Int = nowMs) {
        self.http = http; self.trackers = trackers; self.profile = profile; key = mdblistKey?.nilIfBlank?.trimmed; self.now = now
    }

    public func page(_ a: GroupAddress, from next: String? = nil, anew: Bool = false) async throws -> Page {
        let id = "\(a.url)|\(next ?? "")"
        if !anew, let k = kept[id], now() - k.at < 15 * 60_000 { return k.page }
        let page = try await a.site == .trakt ? trakt(a, next) : mdblist(a, next)
        if kept.count >= 100 { kept = [:] }
        kept[id] = (now(), page)
        return page
    }

    private func mdblist(_ a: GroupAddress, _ next: String?) async throws -> Page {
        guard let key else { throw GroupFailure(words: trKey("Add an MDBList API key in Settings to read this list.")) }
        var url = "https://api.mdblist.com/\(a.path)/items?apikey=\(key.queryEncoded)&limit=100&append_to_response=poster,description"
        if let next { url += "&cursor=\(next.queryEncoded)" }
        let r: HTTPResponse
        do { r = try await http.send(HTTPRequest("GET", url)) } catch is CancellationError { throw CancellationError() } catch { throw GroupFailure(words: trKey("Could not load this MDBList list. Please try again.")) }
        guard r.ok, let o = r.json?.object, let page = Self.mdblist(o) else {
            let words = switch r.status {
            case 401, 403: trKey("MDBList rejected the API key or this list is private.")
            case 404: trKey("MDBList list not found.")
            case 429: trKey("MDBList rate limit reached. Please try again later.")
            default: trKey("Could not load this MDBList list. Please try again.")
            }
            throw GroupFailure(words: words)
        }
        return page
    }

    static func mdblist(_ o: JSON.Object) -> Page? {
        let films = o.array("movies"), shows = o.array("shows"), mixed = o.array("items")
        guard films != nil || shows != nil || mixed != nil else { return nil }
        let all = (films ?? []).compactMap(\.object).map { ($0, "movie") } + (shows ?? []).compactMap(\.object).map { ($0, "show") } + (mixed ?? []).compactMap(\.object).map { ($0, $0.content("mediatype") ?? "") }
        var seen = Set<String>()
        let titles = all.stableSorted(by: { ($0.0.int("rank") ?? 0) < ($1.0.int("rank") ?? 0) }).compactMap { i, kind -> Meta? in
            guard kind == "movie" || kind == "show" else { return nil }
            let film = kind == "movie", imdb = (i.object("ids")?.content("imdb") ?? i.content("imdb_id")).flatMap { $0.wholeMatch(of: /tt\d+/) == nil ? nil : $0 }
            guard let id = imdb ?? (i.object("ids")?.int("tmdb") ?? i.int("id")).flatMap({ $0 > 0 ? "tmdb:\(film ? "movie" : "tv"):\($0)" : nil }), seen.insert(id).inserted else { return nil }
            var m = Meta(id: id, type: film ? "movie" : "series", name: i.content("title") ?? id, poster: i.content("poster"), releaseInfo: i.int("release_year").map(String.init), imdbId: imdb)
            m.description = i.content("description")
            return m
        }
        return Page(titles: titles, next: o.object("pagination")?.content("next_cursor") ?? o.content("next_cursor"))
    }

    private func trakt(_ a: GroupAddress, _ next: String?) async throws -> Page {
        let n = next.flatMap(\.toInt) ?? 1
        let rows: [JSON]
        do { rows = try await trackers.traktList(profile, "/\(a.path)/items?page=\(n)&limit=100") } catch is CancellationError { throw CancellationError() } catch {
            let status = (error as? HTTPStatus)?.status ?? { if case .refused(let s) = error as? BrowseFailure { s } else { 0 } }()
            let words = switch status {
            case 401, 403, 404: trKey("Trakt list not found or private. Connect the owning Trakt account in Settings.")
            case 429: trKey("Trakt rate limit reached. Please try again later.")
            default: trKey("Could not load this Trakt list. Please try again.")
            }
            throw GroupFailure(words: words)
        }
        var seen = Set<String>()
        return Page(titles: rows.compactMap { r in
            let film = r["type"].content == "movie"
            guard film || r["type"].content == "show" else { return nil }
            return TrackerLists.traktTitle(r, movie: film, date: "listed_at")?.meta
        }.filter { seen.insert($0.id).inserted }, next: rows.count == 100 ? String(n + 1) : nil)
    }
}
