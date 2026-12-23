import Foundation

// Letterboxd, read through the Stremboxd bridge as the released app does (src/lib/stremboxd): a public account by its
// name alone, or signed in for the diary, friends and one's own ratings. Reviews are read from letterboxd.com itself.
// The password goes to the bridge once and is kept nowhere; the token is kept where the trackers' are and never logged.

/// The `letterboxd` part of the settings. What this app doesn't know of it stays as it was.
public struct LetterboxdChoice: Hashable, Sendable {
    public struct List: Hashable, Sendable, Identifiable {
        public var id: String
        public var name: String
        public var owner: String?
        public var films: Int?
        public var catalogue: String { "letterboxd-list-\(id)" }
    }

    /// The catalogues there are, with what each shows; `signedIn` ones need the full mode.
    public static let catalogues: [(id: String, label: String, about: String, signedIn: Bool)] = [
        ("letterboxd-watchlist", trKey("Watchlist"), trKey("Shows the films you have saved to watch on Letterboxd."), false),
        ("letterboxd-diary", trKey("Diary"), trKey("Shows everything you have logged, most recent first."), true),
        ("letterboxd-liked", trKey("Liked Films"), trKey("Shows the films you have hearted on Letterboxd."), false),
        ("letterboxd-friends", trKey("Friends"), trKey("Shows what the people you follow have been watching lately."), true),
        ("letterboxd-recommended", trKey("Recommended for You"), trKey("Shows the picks Letterboxd makes from your own viewing history."), true),
        ("letterboxd-popular", trKey("Popular This Week"), trKey("Shows the films the whole of Letterboxd is watching right now."), false),
        ("letterboxd-top250", trKey("Top 250"), trKey("Shows the highest rated narrative features of all time."), false),
    ]

    private var o: JSON.Object

    public init(_ settings: JSON.Object?) { o = settings?.object("letterboxd") ?? JSON.Object() }

    public var enabled: Bool { get { o.bool("enabled") ?? false } set { o["enabled"] = .bool(newValue) } }
    public var full: Bool { get { o.content("mode") == "full" } set { o["mode"] = newValue ? "full" : "public" } }
    public var username: String { get { o.content("username")?.trimmed ?? "" } set { o["username"] = .string(newValue.trimmed) } }
    public var ratingsOnPosters: Bool { get { o.bool("showRatingsOnPosters") ?? true } set { o["showRatingsOnPosters"] = .bool(newValue) } }
    public var picked: [String] { get { strings("selectedCatalogs") } set { o["selectedCatalogs"] = .array(newValue.map(JSON.string)) } }
    public var hidden: [String] { get { strings("hiddenCatalogs") } set { o["hiddenCatalogs"] = .array(newValue.map(JSON.string)) } }
    public var order: [String] { strings("catalogOrder") }

    public var lists: [List] {
        get {
            (o.array("listRefs") ?? []).compactMap { $0.object }.compactMap { l in
                l.content("id").map { List(id: $0, name: l.content("name") ?? $0, owner: l.content("owner"), films: l.int("filmCount")) }
            }
        }
        set {
            o["listRefs"] = .array(newValue.map { l in
                var x: JSON.Object = ["id": .string(l.id), "name": .string(l.name)]
                if let v = l.owner { x["owner"] = .string(v) }
                if let v = l.films { x["filmCount"] = JSON(v) }
                return .object(x)
            })
        }
    }

    private func strings(_ k: String) -> [String] { (o.array(k) ?? []).compactMap(\.text) }

    public mutating func add(_ l: List) {
        lists = lists.filter { $0.id != l.id } + [l]
        if !picked.contains(l.catalogue) { picked.append(l.catalogue) }
    }

    public mutating func remove(_ l: List) {
        lists.removeAll { $0.id == l.id }
        picked.removeAll { $0 == l.catalogue }
    }

    /// As stored, with the address part the released app reads its catalogues by.
    public var stored: JSON {
        var o = o
        o["encodedConfig"] = .string(address)
        return .object(o)
    }

    /// The choice as the bridge takes it in an address: base64url of JSON (config.ts).
    var address: String {
        let on = Set(picked)
        var c: JSON.Object = ["popular": .bool(on.contains("letterboxd-popular")), "top250": .bool(on.contains("letterboxd-top250"))]
        if on.contains("letterboxd-watchlist") { c["watchlist"] = true }
        if on.contains("letterboxd-liked") { c["likedFilms"] = true }
        var all = JSON.Object()
        if !username.isEmpty { all["u"] = .string(username) }
        all["c"] = .object(c)
        all["l"] = .array(lists.map { .string($0.id) })
        all["r"] = .bool(ratingsOnPosters)
        return Data(JSON.object(all).serialized.utf8).base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }

    /// What the bridge is told of it while signed in (buildServerPreferences).
    var preferences: JSON {
        func has(_ id: String) -> JSON { .bool(picked.contains("letterboxd-" + id)) }
        return ["catalogs": ["watchlist": has("watchlist"), "diary": has("diary"), "friends": has("friends"), "popular": has("popular"), "top250": has("top250"), "likedFilms": has("liked"), "recommended": has("recommended")],
                "ownLists": .array(lists.map { .string($0.id) }), "externalLists": [], "showActions": true, "showRatings": true]
    }
}

public struct LetterboxdFailure: Error, Hashable, Sendable {
    /// The bridge's own words where it gave some.
    public var words: String
    static let unreachable = LetterboxdFailure(words: trKey("Could not reach Stremboxd. Check your connection."))
}

public struct LetterboxdRow: Hashable, Sendable, Identifiable {
    /// "letterboxd-letterboxd-watchlist": the released app's name for the row, which an arranged Home keeps.
    public let id: String
    public let name: String
    public let items: [Meta]
}

/// How a film stands with the viewer and everyone else, and the bridge's own pages that change it.
public struct LetterboxdFilm: Hashable, Sendable {
    public var rating: Double?, ratings = 0
    public var mine: Double?
    public var watched = false, liked = false, inWatchlist = false
    public var page: String?
    public var rate: String?, watch: String?, like: String?, save: String?
    public init() {}
}

public struct LetterboxdReview: Hashable, Sendable, Identifiable {
    public var text: String
    public var author: String
    public var authorPage: String?
    public var avatar: String?
    /// "★★★½"
    public var stars: String?
    public var language: String?
    public var date: Int?
    public var page: String
    var rest: String?
    public var id: String { author + "\u{0}" + text.prefix(80) }

    /// "★★★½" → 3.5
    public var score: Double? {
        guard let stars else { return nil }
        let n = Double(stars.count { $0 == "★" }) + (stars.contains("½") ? 0.5 : 0)
        return n > 0 ? n : nil
    }
}

public struct LetterboxdReviews: Hashable, Sendable {
    public enum Sort: String, CaseIterable, Sendable {
        case popular, newest, highest, lowest, longest
        var path: String {
            switch self { case .popular, .longest: "by/activity/"; case .newest: "by/added/"; case .highest: "by/entry-rating/"; case .lowest: "by/entry-rating-lowest/" }
        }
    }
    public var list: [LetterboxdReview] = []
    /// A later page was refused, and the film's own page filled in.
    public var partial = false
    /// The order asked for couldn't be had: the film's page has no dates.
    public var unsorted = false
}

public actor Letterboxd {
    public static let key = "harbor.letterboxd.session.v1"
    public static let bridge = "https://api.stremboxd.com"

    public struct Session: Hashable, Sendable {
        var token: String
        public var user: String
        public var username: String
        public var displayName: String?
        /// As stored, for what this app doesn't read.
        var stored: String

        init?(_ text: String?) {
            guard let text, let o = (try? JSON(parsing: text))?.object, let token = o.content("userToken"), let user = o.content("userId"), let name = o.content("username"), o.int("loginAt") != nil else { return nil }
            self.token = token; self.user = user; username = name; displayName = o.content("displayName"); stored = text
        }
    }

    public enum SignIn: Hashable, Sendable { case done(username: String), needsCode, failed(String) }

    private let trackers: Trackers
    private let http: HTTPClient
    private let now: @Sendable () -> Int
    private var kept: [String: (at: Int, metas: [Meta])] = [:]
    private var names: [String: (at: Int, names: [String: String])] = [:]
    private var slugs: [String: String] = [:]
    /// What the bridge was last told for a user, so that it isn't told again at every launch.
    private var told: [String: JSON] = [:]

    public init(trackers: Trackers, http: HTTPClient, now: @escaping @Sendable () -> Int = nowMs) { self.trackers = trackers; self.http = http; self.now = now }

    // MARK: The connection

    public func session(_ profile: String) async -> Session? { Session(await trackers.signin(profile, Self.key)) }

    /// Whether there is anything to show: signed in, or a public name.
    public func active(_ profile: String, _ c: LetterboxdChoice) async -> Bool {
        guard c.enabled else { return false }
        return c.full ? await session(profile) != nil : !c.username.isEmpty
    }

    public func signIn(_ profile: String, username: String, password: String, code: String?, _ c: LetterboxdChoice) async -> SignIn {
        var body: JSON.Object = ["username": .string(username.trimmed), "password": .string(password)]
        if let code = code?.trimmed.nilIfBlank { body["totp"] = .string(code) }
        guard let r = try? await http.send(.json("POST", Self.bridge + "/auth/login", .object(body))) else { return .failed(LetterboxdFailure.unreachable.words) }
        let o = r.json?.object
        guard r.ok else {
            if o?.content("code") == "2FA_REQUIRED" { return .needsCode }
            return .failed(o?.content("error") ?? "Stremboxd error (\(r.status)).")
        }
        guard let o, let token = o.content("userToken"), let u = o.object("user"), let id = u.content("id"), let name = u.content("username") else { return .failed(trKey("Unexpected response from Stremboxd.")) }
        var s: JSON.Object = ["userToken": .string(token), "userId": .string(id), "username": .string(name), "displayName": JSON(u.content("displayName")), "loginAt": JSON(now())]
        if let lists = o["lists"] { s["lists"] = lists }
        await trackers.connectOwn(profile, Self.key, JSON.object(s).serialized)
        forget()
        var c = c
        c.full = true
        await tell(profile, c)
        return .done(username: name)
    }

    public func disconnect(_ profile: String) async {
        guard await trackers.source(profile, Self.key) == "own" else { return }
        await trackers.keep(profile, Self.key, nil)
        forget()
    }

    private func forget() { kept = [:]; names = [:] }

    /// Which catalogues are on, for the bridge to make them (updateLetterboxdPreferences).
    public func tell(_ profile: String, _ c: LetterboxdChoice) async {
        guard c.full, let s = await session(profile), told[s.user] != c.preferences else { return }
        guard let r = try? await http.send(.json("POST", Self.bridge + "/auth/preferences", ["userToken": .string(s.token), "preferences": c.preferences])), r.ok else { return }
        told[s.user] = c.preferences
        forget()
    }

    /// How many catalogues the bridge has for a public name.
    public func check(_ c: LetterboxdChoice) async throws -> Int {
        guard let r = try? await http.send(HTTPRequest("GET", "\(Self.bridge)/\(c.address)/manifest.json")) else { throw LetterboxdFailure.unreachable }
        guard r.ok else { throw LetterboxdFailure(words: r.status == 400 ? trKey("Invalid configuration.") : "Stremboxd error (\(r.status)).") }
        guard let o = r.json?.object, o.content("id") == "community.stremboxd" else { throw LetterboxdFailure(words: trKey("Unexpected response from Stremboxd.")) }
        let all = (o.array("catalogs") ?? []).compactMap { $0["id"]?.text }
        if all.isEmpty { throw LetterboxdFailure(words: trKey("No catalogs returned for this configuration.")) }
        if !c.username.isEmpty, !all.contains("letterboxd-watchlist") {
            throw LetterboxdFailure(words: trKey("Letterboxd did not return a watchlist for this username. Check the username is correct and public."))
        }
        return all.count
    }

    public func list(at address: String) async -> LetterboxdChoice.List? {
        guard let r = try? await http.send(.json("POST", Self.bridge + "/auth/resolve-list-public", ["url": .string(address.trimmed)])), r.ok, let o = r.json?.object, let id = o.content("id") else { return nil }
        return .init(id: id, name: o.content("name") ?? id, owner: o.content("owner"), films: o.int("filmCount"))
    }

    // MARK: Catalogues

    /// A hundred films of one catalogue; signed in, private ones too.
    public func page(_ profile: String, _ c: LetterboxdChoice, _ catalogue: String, page: Int = 1) async throws -> [Meta] {
        let s = c.full ? await session(profile) : nil, skip = (page - 1) * 100
        let id = s != nil && catalogue == "letterboxd-liked" ? "letterboxd-liked-films" : catalogue
        let url = "\(Self.bridge)/\(s.map { "stremio/\($0.user)" } ?? c.address)/catalog/movie/\(id)" + (skip > 0 ? "/skip=\(skip).json" : ".json")
        if let k = kept[url], now() - k.at < 15 * 60_000 { return k.metas }
        let o = try await http.getObject(url)
        let metas = (o.array("metas") ?? []).compactMap { j -> Meta? in
            guard let m = j.object, let id = m.content("id"), let name = m.content("name") else { return nil }
            var out = Meta(id: id, type: "movie", name: name, imdbRating: m.content("imdbRating"))
            out.poster = m.content("poster"); out.background = m.content("background"); out.description = m.content("description")
            out.releaseInfo = m.content("releaseInfo") ?? m.int("year").map(String.init)
            out.genres = (m.array("genres") ?? []).compactMap(\.text)
            return out
        }
        if kept.count > 64 { kept = [:] }
        kept[url] = (now(), metas)
        return metas
    }

    /// The watchlist as My Library shows it.
    public func watchlist(_ profile: String, _ c: LetterboxdChoice) async throws -> [LibraryEntry] {
        try await page(profile, c, "letterboxd-watchlist").map { TrackedTitle(meta: $0).saved }
    }

    private static let places = ["watchlist": 0, "diary": 1, "liked": 2, "friends": 3, "recommended": 4, "popular": 5, "top250": 6]

    /// The catalogues picked, as rows for Home, Movies and Discover: in the order arranged, none with less than four films.
    public func rows(_ profile: String, _ c: LetterboxdChoice) async -> [LetterboxdRow] {
        guard await active(profile, c) else { return [] }
        let s = c.full ? await session(profile) : nil
        let needSignIn = Set(LetterboxdChoice.catalogues.filter(\.signedIn).map(\.id)), order = c.order
        func rank(_ id: String) -> Int { order.firstIndex(of: id) ?? 1000 + (Self.places[String(id.dropFirst(11))] ?? 99) }
        let wanted = c.picked.filter { !c.hidden.contains($0) && (s != nil || !needSignIn.contains($0)) }.sorted { (rank($0), $0) < (rank($1), $1) }
        guard !wanted.isEmpty else { return [] }
        let theirs = await catalogueNames(s, c)
        return await withTaskGroup(of: (Int, LetterboxdRow?).self) { group in
            for (i, id) in wanted.enumerated() {
                group.addTask { [self] in
                    guard let items = try? await page(profile, c, id), items.count >= 4 else { return (i, nil) }
                    let list = c.lists.first { $0.catalogue == id }
                    let name = theirs[id] ?? theirs[id + "-films"] ?? list.map { l in l.name + (l.owner.map { " · \($0)" } ?? "") } ?? LetterboxdChoice.catalogues.first { $0.id == id }?.label ?? id
                    return (i, LetterboxdRow(id: "letterboxd-\(id)", name: name, items: items))
                }
            }
            var out = [LetterboxdRow?](repeating: nil, count: wanted.count)
            for await (i, r) in group { out[i] = r }
            return out.compactMap { $0 }
        }
    }

    /// The bridge's own names: "karsten's Watchlist".
    private func catalogueNames(_ s: Session?, _ c: LetterboxdChoice) async -> [String: String] {
        let url = "\(Self.bridge)/\(s.map { "stremio/\($0.user)" } ?? c.address)/manifest.json"
        if let k = names[url], now() - k.at < 86_400_000 { return k.names }
        guard let o = try? await http.getObject(url) else { return [:] }
        let found = Dictionary((o.array("catalogs") ?? []).compactMap { j in j["id"]?.text.flatMap { id in j["name"]?.text.map { (id, $0) } } }) { a, _ in a }
        names[url] = (now(), found)
        return found
    }

    // MARK: One film

    /// A film's own page on letterboxd.com, by its IMDb number.
    public nonisolated static func page(imdb: String) -> String { "https://letterboxd.com/imdb/\(imdb)/" }

    /// How a film stands with the signed-in viewer; nil when signed out, or where the bridge doesn't know it.
    public func film(_ profile: String, imdb: String) async -> LetterboxdFilm? {
        guard let s = await session(profile), let o = try? await http.getObject("\(Self.bridge)/stremio/\(s.user)/stream/movie/\(imdb.queryEncoded).json"),
              let streams = o.array("streams"), !streams.isEmpty else { return nil }
        return Self.film(streams)
    }

    static func film(_ streams: [JSON]) -> LetterboxdFilm {
        var f = LetterboxdFilm()
        for s in streams.compactMap(\.object) {
            let url = s.content("externalUrl") ?? ""
            if s.content("name") == "Letterboxd" || !url.contains("/action/") && f.page == nil {
                f.page = url.nilIfBlank
                for line in (s.content("description") ?? "").split(on: "\n") {
                    if let m = line.firstMatch(of: /(\d+\.\d+)\s*\/\s*5/) { f.rating = Double(m.1) }
                    if line.contains("✓ Watched") { f.watched = true }
                    if line.contains("♥ Liked") { f.liked = true }
                    if line.contains("In Watchlist") { f.inWatchlist = true }
                    if let m = line.firstMatch(of: /Your rating:.*?(\d+\.\d+)/) { f.mine = Double(m.1) }
                    if let m = line.firstMatch(of: /\(([\d.]+)([KM]?)\s*ratings\)/) { f.ratings = Int((Double(m.1) ?? 0) * (m.2 == "K" ? 1000 : m.2 == "M" ? 1_000_000 : 1)) }
                }
            }
            if url.contains("/rate/") { f.rate = url }
            if url.contains("/watched/") { f.watch = url }
            if url.contains("/liked/") { f.like = url }
            if url.contains("/watchlist/") { f.save = url }
        }
        return f
    }

    public enum Mark: Hashable, Sendable { case watched, liked, watchlist }

    /// Sets one of the marks through the address the bridge gave for it; whether it took it.
    public func set(_ m: Mark, _ on: Bool, of f: LetterboxdFilm) async -> Bool {
        let to = switch m { case .watched: f.watch; case .liked: f.like; case .watchlist: f.save }
        guard let to, var u = Self.action(to) else { return false }
        u.percentEncodedQueryItems = (u.percentEncodedQueryItems ?? []).filter { $0.name != "set" } + [.init(name: "set", value: String(on))]
        return await press(u)
    }

    /// Half a star to five; nil takes the rating back.
    public func rate(_ stars: Double?, _ f: LetterboxdFilm) async -> Bool {
        guard let to = f.rate, var u = Self.action(to) else { return false }
        // /action/<user>/rate/<film> is a page to rate on; what that page sends goes one further.
        let parts = u.path.split(separator: "/")
        guard parts.count == 4, parts[2] == "rate" else { return false }
        u.path += "/submit"
        u.percentEncodedQueryItems = (u.percentEncodedQueryItems ?? []).filter { ["imdb", "tok"].contains($0.name) } + [.init(name: "rating", value: stars.map { String(format: "%.1f", min(5, max(0.5, $0))) } ?? "remove")]
        return await press(u)
    }

    /// Only the bridge's own actions: the addresses come from outside.
    private static func action(_ url: String) -> URLComponents? { url.hasPrefix(bridge + "/action/") ? URLComponents(string: url) : nil }

    private func press(_ u: URLComponents) async -> Bool {
        guard let url = u.string, let r = try? await http.send(HTTPRequest("GET", url)) else { return false }
        return r.ok
    }

    // MARK: Reviews

    /// A page of letterboxd.com; nil when it is refused or asks whether this is a person.
    private func html(_ url: String) async -> String? {
        let headers = ["Accept": "text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", "Accept-Language": "en-US,en;q=0.9"]
        guard let r = try? await http.send(HTTPRequest("GET", url, headers: headers)), r.ok else { return nil }
        let text = r.text
        return text.contains("Just a moment...") || text.contains("__cf_chl_opt") ? nil : text
    }

    private func slug(_ imdb: String, _ film: String?) async -> String? {
        if let s = slugs[imdb] { return s }
        guard let film, let m = film.firstMatch(of: /letterboxd\.com\/film\/([^\/"'?\s#]+)/) else { return nil }
        slugs[imdb] = String(m.1)
        return slugs[imdb]
    }

    /// A film's reviews: the first pages in the order asked for, one after another. Where those are refused, what stands on the film's own page.
    public func reviews(imdb: String, _ sort: LetterboxdReviews.Sort) async -> LetterboxdReviews {
        var film = slugs[imdb] == nil ? await html(Self.page(imdb: imdb)) : nil
        if slugs[imdb] == nil, film == nil { return LetterboxdReviews() }
        let slug = await slug(imdb, film), base = slug.map { "https://letterboxd.com/film/\($0)/reviews/" } ?? Self.page(imdb: imdb)
        var out: [LetterboxdReview] = [], refused = slug == nil
        if slug != nil {
            for n in 1...3 {
                guard let page = await html(base + sort.path + (n > 1 ? "page/\(n)/" : "")) else { refused = true; break }
                let found = Self.reviews(in: page, page: base)
                if found.isEmpty { break }
                out += found
            }
        }
        let some = !out.isEmpty
        if refused {
            if film == nil { film = await html(Self.page(imdb: imdb)) }
            let seen = Set(out.map(\.id))
            out += film.map { Self.reviews(in: $0, page: base).filter { !seen.contains($0.id) } } ?? []
        }
        out = await whole(out)
        switch sort {
        case .longest: out = out.stableSorted(by: { $0.text.count > $1.text.count })
        // One without stars goes last either way.
        case .highest where refused: out = out.stableSorted(by: { $0.score ?? -1 > $1.score ?? -1 })
        case .lowest where refused: out = out.stableSorted(by: { $0.score ?? 6 < $1.score ?? 6 })
        default: break
        }
        return LetterboxdReviews(list: out, partial: some && refused, unsorted: sort == .newest && refused && !out.isEmpty)
    }

    /// What the people a member follows wrote.
    public func friendsReviews(username: String, imdb: String) async -> [LetterboxdReview] {
        guard username.wholeMatch(of: /[A-Za-z0-9_]+/) != nil, let slug = slugs[imdb] == nil ? await slug(imdb, await html(Self.page(imdb: imdb))) : slugs[imdb] else { return [] }
        let url = "https://letterboxd.com/\(username)/friends/film/\(slug)/reviews/"
        return await html(url).map { Self.reviews(in: $0, page: url) } ?? []
    }

    /// Lists cut a long review short; the rest stands on a page of its own.
    private func whole(_ list: [LetterboxdReview]) async -> [LetterboxdReview] {
        var out = list
        let cut = list.indices.filter { list[$0].text.hasSuffix("…") || list[$0].text.hasSuffix("...") }.filter { list[$0].rest?.wholeMatch(of: /\/s\/full-text\/[\w:-]+\/?/) != nil }
        for start in stride(from: 0, to: cut.count, by: 3) {
            await withTaskGroup(of: (Int, String?).self) { group in
                for i in cut[start..<min(start + 3, cut.count)] {
                    let path = list[i].rest!
                    group.addTask { [self] in (i, await html("https://letterboxd.com" + path).flatMap(Self.fullText)) }
                }
                for await (i, text) in group { if let text { out[i].text = text } }
            }
        }
        return out
    }

    static func reviews(in html: String, page: String) -> [LetterboxdReview] {
        html.matches(of: /<article\b[^>]*class="[^"]*\bproduction-viewing\b[^"]*"[^>]*>(.*?)<\/article>/.dotMatchesNewlines()).compactMap { match in
            let a = String(match.1)
            guard let open = a.firstMatch(of: /<(\w+)\b[^>]*class="[^"]*\bjs-review-body\b[^"]*"[^>]*>/) else { return nil }
            let tag = String(open.0), text = Markup.text(Markup.inside(a, from: open.range.upperBound, tag: String(open.1)))
            guard !text.isEmpty else { return nil }
            func whole(_ p: String) -> String { p.hasPrefix("http") ? p : "https://letterboxd.com\(p)" }
            let avatar = a.firstMatch(of: /<a\b[^>]*class="[^"]*\bavatar\b[^"]*"[^>]*>(.*?)<\/a>/.dotMatchesNewlines())
            let stars = a.firstMatch(of: /class="[^"]*\binline-rating\b[^"]*"[^>]*>.*?<svg\b[^>]*>/.dotMatchesNewlines()).flatMap { m in
                String(m.0).matches(of: /<svg\b[^>]*>/).last.flatMap { Markup.attribute("aria-label", of: String($0.0)) }
            }
            let name = a.firstMatch(of: /<(\w+)\b[^>]*class="[^"]*\bdisplayname\b[^"]*"[^>]*>/).map { Markup.text(Markup.inside(a, from: $0.range.upperBound, tag: String($0.1))) }
            let day = a.firstMatch(of: /<time\b[^>]*>/).flatMap { Markup.attribute("datetime", of: String($0.0)) }
            return LetterboxdReview(
                text: text, author: name ?? "", authorPage: avatar.flatMap { Markup.attribute("href", of: String($0.0.prefix { $0 != ">" }) + ">") }.map(whole),
                avatar: avatar.flatMap { String($0.1).firstMatch(of: /<img\b[^>]*>/) }.flatMap { Markup.attribute("src", of: String($0.0)) }.map(whole),
                stars: stars, language: Markup.attribute("lang", of: tag), date: day.flatMap { PublicMetaDb.date($0) ?? ISODate.dateMs($0) }, page: page, rest: Markup.attribute("data-full-text-url", of: tag))
        }
    }

    static func fullText(_ html: String) -> String? {
        var h = html
        if let open = html.firstMatch(of: /<(\w+)\b[^>]*class="[^"]*\b(?:js-review-body|body-text)\b[^"]*"[^>]*>/) { h = Markup.inside(html, from: open.range.upperBound, tag: String(open.1)) } else if html.contains("<html") || html.contains("<div") { return nil }
        return Markup.text(h).nilIfBlank
    }
}

/// The little of HTML that a page's text needs.
enum Markup {
    static func attribute(_ name: String, of tag: String) -> String? {
        guard let r = tag.range(of: " \(name)=\"") else { return nil }
        return decoded(String(tag[r.upperBound...].prefix { $0 != "\"" })).nilIfBlank
    }

    /// What stands between an opened tag and its own end.
    static func inside(_ html: String, from: String.Index, tag: String) -> String {
        var depth = 1, at = from
        while let r = html.range(of: "<", range: at..<html.endIndex) {
            let rest = html[r.upperBound...]
            if rest.hasPrefix("/\(tag)>") {
                depth -= 1
                if depth == 0 { return String(html[from..<r.lowerBound]) }
            } else if rest.hasPrefix("\(tag)>") || rest.hasPrefix("\(tag) ") { depth += 1 }
            at = r.upperBound
        }
        return String(html[from...])
    }

    /// Words alone, a blank line between paragraphs.
    static func text(_ html: String) -> String {
        let marked = html.replacing(/\s+/, with: " ").replacing(/<br\s*\/?>/, with: "\n").replacing(/<\/p>\s*/, with: "\n\n").replacing(/<[^>]+>/, with: "")
        return decoded(marked).split(on: "\n").map(\.trimmed).joined(separator: "\n").replacing(/\n{3,}/, with: "\n\n").trimmed
    }

    static func decoded(_ s: String) -> String {
        guard s.contains("&") else { return s }
        let named = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": "\u{a0}", "rsquo": "’", "lsquo": "‘", "rdquo": "”", "ldquo": "“", "hellip": "…", "mdash": "—", "ndash": "–"]
        return s.replacing(/&(#x?)?([0-9A-Za-z]+);/) { m in
            let v = String(m.2)
            guard let kind = m.1 else { return named[v] ?? String(m.0) }
            return UInt32(v, radix: kind.count == 2 ? 16 : 10).flatMap(Unicode.Scalar.init).map(String.init) ?? String(m.0)
        }
    }
}
