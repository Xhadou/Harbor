import Foundation

// PublicMetaDB (publicmetadb.com), connected with a key from its site: what is watched and how far is told to it,
// its lists show in My Library, and a title can be put on one (src/lib/publicmetadb). The key is a sign-in like the
// trackers' and lives where theirs do; it is never logged.

/// A title, or an episode of it, as PublicMetaDB names it.
public struct PmdbTarget: Codable, Hashable, Sendable {
    public var tmdb: Int?
    public var isMovie: Bool
    public var season: Int?
    public var episode: Int?
    /// Another site's number, where TMDB's isn't known: "imdb", "mal", "anilist".
    public var idType: String?
    public var idValue: String?

    public init(tmdb: Int? = nil, isMovie: Bool, season: Int? = nil, episode: Int? = nil, idType: String? = nil, idValue: String? = nil) {
        self.tmdb = tmdb; self.isMovie = isMovie; self.season = season; self.episode = episode; self.idType = idType; self.idValue = idValue
    }

    var media: String { isMovie ? "movie" : "tv" }

    /// From an id as it stands (stremioIdToPmdbTarget): `tmdb:tv:5`, `tt1:1:2`, `mal:5`, `anilist:5`.
    public static func of(_ id: String, isMovie: Bool, episode: SeasonEpisode? = nil) -> PmdbTarget? {
        let parts = id.split(on: ":")
        func with(_ t: PmdbTarget, _ at: Int) -> PmdbTarget {
            var t = t
            if t.isMovie { return t }
            if parts.count >= at + 2, let s = parts[at].toInt, let e = parts[at + 1].toInt { (t.season, t.episode) = (s, e) } else { (t.season, t.episode) = (episode?.season, episode?.episode) }
            return t
        }
        switch parts[0] {
        case "tmdb":
            guard parts.count >= 3, let n = parts[2].toInt, n > 0, parts[1] == "movie" || parts[1] == "tv" else { return nil }
            return with(PmdbTarget(tmdb: n, isMovie: parts[1] == "movie"), 3)
        case "mal", "anilist":
            guard parts.count >= 2, parts[1].toInt != nil else { return nil }
            return with(PmdbTarget(isMovie: isMovie, idType: parts[0], idValue: parts[1]), .max / 2)
        default:
            guard parts[0].wholeMatch(of: /tt\d+/) != nil else { return nil }
            return with(PmdbTarget(isMovie: isMovie && parts.count < 3 && episode == nil, idType: "imdb", idValue: parts[0]), 1)
        }
    }
}

public struct PmdbList: Hashable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let isWatchlist: Bool
    public let count: Int
}

public struct PmdbListItem: Hashable, Sendable, Identifiable {
    public let id: String
    public let tmdb: Int
    public let isMovie: Bool
    public var title: String?
    public var poster: String?
    public var year: Int?
    public var added: Int?

    init?(_ o: JSON.Object) {
        guard let id = o.content("id"), let n = o.int("tmdb_id"), let media = o.content("media_type"), media == "movie" || media == "tv" else { return nil }
        self.id = id; tmdb = n; isMovie = media == "movie"
        title = o.content("title"); year = o.int("year"); added = o.content("created").flatMap(PublicMetaDb.date)
        // A whole address, TMDB's path, or nothing.
        let p = o.content("poster")?.trimmed ?? ""
        poster = p.hasPrefix("http://") || p.hasPrefix("https://") ? p : p.hasPrefix("/") && p.count > 1 ? "https://image.tmdb.org/t/p/w500\(p)" : nil
    }

    public var meta: Meta {
        var m = Meta(id: "tmdb:\(isMovie ? "movie" : "tv"):\(tmdb)", type: isMovie ? "movie" : "series", name: title ?? "\(isMovie ? "Movie" : "Series") (\(tmdb))")
        m.poster = poster
        m.releaseInfo = year.map(String.init)
        return m
    }

    /// As My Library sorts and groups it.
    public var saved: LibraryEntry { var t = TrackedTitle(meta: meta); t.date = added; return t.saved }
}

/// Where a playback was left, by PublicMetaDB.
public struct PmdbPlace: Hashable, Sendable, Identifiable {
    public let id: String
    public let target: PmdbTarget
    public let pos: Int
    public let dur: Int
    public let title: String?
    public let poster: String?
    public let at: Int

    func id(_ n: Int) -> String { "tmdb:\(target.media):\(n)" }
}

/// Where a title stands on the list "Add to PMDB" goes to.
public struct PmdbStanding: Hashable, Sendable {
    public var target: PmdbTarget
    /// The list's own name; nil when the first press is what makes it.
    public var list: String?
    public var on: Bool
}

public enum PmdbFailure: Error, Hashable, Sendable {
    case signedOut, read, missing, create, add, remove

    /// The released app's words (PmdbListError).
    public var words: String {
        switch self {
        case .signedOut, .read: trKey("Couldn't load PublicMetaDB lists. Try refreshing.")
        case .missing: trKey("This PublicMetaDB list is unavailable. Choose another list in Library.")
        case .create: trKey("Couldn't create your PublicMetaDB watchlist. Try again.")
        case .add: trKey("Couldn't add this title to the PublicMetaDB list. Try again.")
        case .remove: trKey("Couldn't remove this title from the PublicMetaDB list. Try again.")
        }
    }
}

public actor PublicMetaDb {
    /// The released app's key, under which the vault carries it.
    public static let key = "harbor.publicmetadb.session.v1"
    public static let site = "https://publicmetadb.com"

    public struct Session: Hashable, Sendable {
        var apiKey: String
        public var username: String?
        var validatedAt: Int

        init(apiKey: String, username: String?, validatedAt: Int) { self.apiKey = apiKey; self.username = username; self.validatedAt = validatedAt }

        init?(_ text: String?) {
            guard let o = text.flatMap({ try? JSON(parsing: $0) })?.object, let key = o.content("apiKey") else { return nil }
            self.init(apiKey: key, username: o.content("username"), validatedAt: o.int("validatedAt") ?? 0)
        }

        var stored: String {
            var o: JSON.Object = ["apiKey": .string(apiKey), "validatedAt": JSON(validatedAt)]
            if let username { o["username"] = .string(username) }
            return JSON.object(o).serialized
        }
    }

    private let trackers: Trackers
    private let http: HTTPClient
    private let store: Store
    private let now: @Sendable () -> Int
    private let sleep: @Sendable (Int) async throws -> Void
    /// Whether TMDB has all of a show's episodes in one season, where it can be asked.
    private let oneSeason: @Sendable (Int) async -> Bool?
    /// One request after another, 50 ms apart: the site allows 300 in ten seconds.
    private var line: Task<Void, Never>?
    private var askedAt = 0
    private var lists: (session: Session, lists: [PmdbList])?

    private static let gap = 50, tries = 3
    private static let waitingFor = 7 * 86_400_000, mostWaiting = 20
    private static let unknownFor = 86_400_000

    public init(trackers: Trackers, http: HTTPClient, store: Store, now: @escaping @Sendable () -> Int = nowMs,
                sleep: @escaping @Sendable (Int) async throws -> Void = { try await Task.sleep(for: .milliseconds($0)) },
                oneSeason: @escaping @Sendable (Int) async -> Bool? = { _ in nil }) {
        self.trackers = trackers; self.http = http; self.store = store; self.now = now; self.sleep = sleep; self.oneSeason = oneSeason
    }

    // MARK: The connection

    public func session(_ profile: String) async -> Session? { Session(await trackers.signin(profile, Self.key)) }

    /// The profile's own connection from here on. False when the key isn't taken, or the site can't be reached.
    public func connect(_ profile: String, key: String, username: String?) async -> Bool {
        let key = key.trimmed
        guard !key.isEmpty, await takes(key) else { return false }
        await trackers.connectOwn(profile, Self.key, Session(apiKey: key, username: username?.trimmed.nilIfBlank, validatedAt: now()).stored)
        return true
    }

    /// Whether the key kept still works.
    public func verify(_ profile: String) async -> Bool {
        guard let s = await session(profile) else { return false }
        return await takes(s.apiKey)
    }

    private func takes(_ key: String) async -> Bool {
        (try? await http.send(HTTPRequest("GET", Self.site + "/api/external/ratings?tmdb_id=550&media_type=movie", headers: ["Accept": "application/json", "Authorization": "Bearer \(key)"])))?.ok == true
    }

    public func rename(_ profile: String, _ username: String) async {
        guard var s = await session(profile), await trackers.source(profile, Self.key) == "own" else { return }
        s.username = username.trimmed.nilIfBlank
        await trackers.connectOwn(profile, Self.key, s.stored)
    }

    public func disconnect(_ profile: String) async {
        guard await trackers.source(profile, Self.key) == "own" else { return }
        await trackers.keep(profile, Self.key, nil)
        lists = nil
        store.remove(Self.listKey(profile))
        store.remove(Self.waitingKey(profile))
    }

    // MARK: Asking

    /// The answer's body; nil for an empty one. Ends when the profile's connection changes meanwhile.
    private func ask(_ profile: String, _ method: String, _ path: String, _ body: JSON? = nil) async throws -> JSON? {
        guard let s = await session(profile) else { throw PmdbFailure.signedOut }
        let before = line
        let job = Task { () throws -> JSON? in
            await before?.value
            return try await send(profile, s, method, path, body)
        }
        line = Task { _ = try? await job.value }
        return try await withTaskCancellationHandler { try await job.value } onCancel: { job.cancel() }
    }

    private func send(_ profile: String, _ s: Session, _ method: String, _ path: String, _ body: JSON?) async throws -> JSON? {
        var r = HTTPResponse(status: 0, body: Data())
        for attempt in 0...Self.tries {
            guard await session(profile) == s else { throw CancellationError() }
            let wait = Self.gap - (now() - askedAt)
            if wait > 0 { try await sleep(min(wait, Self.gap)) }
            askedAt = now()
            let headers = ["Accept": "application/json", "Authorization": "Bearer \(s.apiKey)"]
            r = try await http.send(body.map { .json(method, Self.site + path, $0, headers: headers) } ?? HTTPRequest(method, Self.site + path, headers: headers))
            guard [429, 500, 502, 503].contains(r.status), attempt < Self.tries else { break }
            try await sleep(r.retryAfter.map { min($0, 60) * 1000 } ?? min(1000 << attempt, 8000))
        }
        guard await session(profile) == s else { throw CancellationError() }
        // Refused: gone here only, so a newer key from another device takes its place.
        if r.status == 401 { await trackers.expire(profile, Self.key) }
        guard r.ok else { throw HTTPStatus(status: r.status) }
        return r.body.isEmpty ? nil : r.json
    }

    static func date(_ text: String) -> Int? {
        // "2026-01-02 03:04:05.000Z" as PocketBase writes it, or with a T.
        let t = text.replacing(" ", with: "T")
        return ((try? Date(t, strategy: .iso8601.year().month().day().time(includingFractionalSeconds: true))) ?? (try? Date(t, strategy: .iso8601)))
            .map { Int($0.timeIntervalSince1970 * 1000) }
    }

    /// Every page of a list; one that breaks off is worse than none.
    private func pages(_ profile: String, _ path: String) async throws -> [JSON.Object] {
        var out: [JSON.Object] = [], seen = Set<String>()
        for page in 1...100 {
            guard let o = try await ask(profile, "GET", "\(path)?page=\(page)&perPage=100")?.object, let items = o.array("items") else { throw PmdbFailure.read }
            for i in items {
                guard let i = i.object, let id = i.content("id"), seen.insert(id).inserted else { throw PmdbFailure.read }
                out.append(i)
            }
            let total = o.int("total"), all = o.int("totalPages")
            if let total, out.count >= total { return out }
            if items.isEmpty || all.map({ page >= $0 }) == true {
                if let total, out.count < total { throw PmdbFailure.read }
                return out
            }
            if total == nil, all == nil, items.count < 100 { return out }
        }
        throw PmdbFailure.read
    }

    // MARK: Lists

    private static func listKey(_ profile: String) -> String { "pmdb.list.\(profile)" }

    /// The list "Add to PMDB" goes to; nil is the watchlist.
    public func usual(_ profile: String) -> String? { store.string(Self.listKey(profile)) }
    public func setUsual(_ profile: String, _ list: String?) { if let list { store.set(list, for: Self.listKey(profile)) } else { store.remove(Self.listKey(profile)) } }

    public func lists(_ profile: String, anew: Bool = false) async throws -> [PmdbList] {
        guard let s = await session(profile) else { throw PmdbFailure.signedOut }
        if !anew, let lists, lists.session == s { return lists.lists }
        do {
            let found = try await pages(profile, "/api/external/lists").map { o in
                guard let type = o.content("type"), type == "watchlist" || type == "custom" else { throw PmdbFailure.read }
                return PmdbList(id: o.content("id")!, name: o.content("name") ?? "", isWatchlist: type == "watchlist", count: o.int("item_count") ?? 0)
            }
            lists = (s, found)
            return found
        } catch let e as CancellationError { throw e } catch { throw PmdbFailure.read }
    }

    public func items(_ profile: String, of list: String) async throws -> [PmdbListItem] {
        do {
            return try await pages(profile, "/api/external/lists/\(list.queryEncoded)/items").map { o in
                guard let i = PmdbListItem(o), o.content("list_id").map({ $0 == list }) != false else { throw PmdbFailure.read }
                return i
            }
        } catch let e as CancellationError { throw e } catch let e as HTTPStatus where e.status == 404 { throw PmdbFailure.missing } catch { throw PmdbFailure.read }
    }

    /// The list by its id, or the watchlist, which there may not be yet.
    private func list(_ profile: String, _ id: String?, anew: Bool = false) async throws -> PmdbList? {
        let all = try await lists(profile, anew: anew)
        guard let id else { return all.first(where: \.isWatchlist) }
        guard let l = all.first(where: { $0.id == id }) else { throw PmdbFailure.missing }
        return l
    }

    private func made(_ profile: String) async throws -> PmdbList {
        if let l = try await list(profile, nil, anew: true) { return l }
        do {
            let o = try await ask(profile, "POST", "/api/external/lists", ["name": "Watchlist", "type": "watchlist", "is_public": false])?["item"]?.object
            guard let o, let id = o.content("id"), o.content("type") == "watchlist" else { throw PmdbFailure.create }
            lists = nil
            return PmdbList(id: id, name: o.content("name") ?? "Watchlist", isWatchlist: true, count: 0)
        } catch let e as CancellationError { throw e } catch {
            // Its site or another device was first.
            if (error as? HTTPStatus)?.status == 409, let l = try await list(profile, nil, anew: true) { return l }
            throw PmdbFailure.create
        }
    }

    public func put(_ profile: String, _ target: PmdbTarget, on: Bool, list id: String? = nil) async throws {
        guard let n = target.tmdb else { throw on ? PmdbFailure.add : .remove }
        guard let list = try await list(profile, id) else {
            guard on else { return }
            _ = try await made(profile)
            return try await put(profile, target, on: true, list: nil)
        }
        let path = "/api/external/lists/\(list.id.queryEncoded)/items"
        do {
            var answer: JSON?
            if on {
                answer = try await ask(profile, "POST", path, ["tmdb_id": JSON(n), "media_type": .string(target.media)])
            } else {
                guard let i = try await items(profile, of: list.id).first(where: { $0.tmdb == n && $0.isMovie == target.isMovie }) else { return }
                answer = try await ask(profile, "DELETE", "\(path)/\(i.id.queryEncoded)")
            }
            if answer?["success"]?.bool == false { throw on ? PmdbFailure.add : .remove }
            lists = nil
        } catch let e as CancellationError { throw e } catch let e as PmdbFailure { throw e } catch let e as HTTPStatus where e.status == 404 { throw PmdbFailure.missing } catch { throw on ? PmdbFailure.add : .remove }
    }

    /// Whether a title is on the list "Add to PMDB" goes to; nil without a connection, or for a title PublicMetaDB doesn't know.
    public func standing(_ profile: String, _ m: Meta) async throws -> PmdbStanding? {
        guard await session(profile) != nil, let t = await target(m), let known = await resolved(profile, t), let n = known.tmdb else { return nil }
        let l = try await list(profile, usual(profile))
        let on = try await l.asyncMap { try await self.items(profile, of: $0.id).contains { $0.tmdb == n && $0.isMovie == known.isMovie } } ?? false
        return PmdbStanding(target: known, list: l?.name.nilIfBlank, on: on)
    }

    public func toggle(_ profile: String, _ s: PmdbStanding) async throws -> PmdbStanding {
        try await put(profile, s.target, on: !s.on, list: usual(profile))
        var next = s
        next.on.toggle()
        return next
    }

    // MARK: Numbers

    /// A title as PublicMetaDB names it; an anime's own numbering is turned into its show's (ids.ts).
    public func target(_ m: Meta, episode: SeasonEpisode? = nil) async -> PmdbTarget? {
        let isMovie = m.type == "movie"
        guard let kind = ["kitsu", "mal", "anilist", "anidb"].first(where: { m.id.hasPrefix($0 + ":") }) else {
            let id = [m.id, m.imdbId ?? ""].first { $0.hasPrefix("tmdb:") || $0.hasPrefix("tt") }
            return id.flatMap { PmdbTarget.of($0, isMovie: isMovie, episode: episode) }
        }
        let n = m.id.split(on: ":")[1]
        guard let z = await anime(kind, n) else { return PmdbTarget.of(m.id, isMovie: isMovie, episode: episode) }
        let maps = z.object("mappings"), tmdb = maps?.int("themoviedb_id"), imdb = maps?.content("imdb_id")
        let film = isMovie || maps?.content("type")?.uppercased() == "MOVIE"
        var t = PmdbTarget(tmdb: tmdb, isMovie: film && episode == nil, idType: imdb == nil ? nil : "imdb", idValue: imdb)
        if tmdb == nil, imdb == nil {
            guard let mal = maps?.int("mal_id") else { return PmdbTarget.of(m.id, isMovie: isMovie, episode: episode) }
            (t.idType, t.idValue) = ("mal", String(mal))
        }
        if let episode { (t.season, t.episode) = await numbered(episode, z, tmdb) }
        return t
    }

    /// Which season and episode of the whole show an anime's own episode is.
    private func numbered(_ e: SeasonEpisode, _ z: JSON.Object, _ tmdb: Int?) async -> (Int, Int) {
        let there = z.object("episodes")?.object(String(e.episode))
        if let tmdb, let all = there?.int("absoluteEpisodeNumber"), all > 0, await inOneSeason(tmdb) { return (1, all) }
        return (there?.int("seasonNumber") ?? e.season, there?.int("episodeNumber") ?? e.episode)
    }

    private var animes: [String: JSON.Object] = [:]

    private func anime(_ kind: String, _ n: String) async -> JSON.Object? {
        let key = "\(kind)_id=\(n)"
        if let z = animes[key] { return z }
        guard n.toInt != nil, let z = try? await http.getObject("https://api.ani.zip/mappings?\(key)") else { return nil }
        if animes.count > 100 { animes = [:] }
        animes[key] = z
        return z
    }

    /// Shows TMDB has in one long season, where other sites count several.
    private static let long: Set<Int> = [65942, 37854, 46260, 31910, 30984, 73223, 12971, 12609, 46298, 57243, 46261, 2362, 70881, 1434, 46262, 1433, 45790, 60572, 67075]

    private func inOneSeason(_ tmdb: Int) async -> Bool { if Self.long.contains(tmdb) { true } else { await oneSeason(tmdb) ?? false } }

    /// With TMDB's number, which most calls need; PublicMetaDB knows it by the others. What it doesn't know is asked again a day later.
    public func resolved(_ profile: String, _ t: PmdbTarget) async -> PmdbTarget? {
        if t.tmdb != nil { return t }
        guard let type = t.idType, let value = t.idValue else { return nil }
        let key = "\(type):\(value)"
        var known = store.string("pmdb.numbers").flatMap { try? JSON(parsing: $0) }?.object ?? JSON.Object()
        var found = known.object(key)
        if found == nil || found!.int("tmdb") == nil && now() - (found!.int("at") ?? 0) >= Self.unknownFor {
            var next: JSON.Object = ["at": JSON(now())]
            do {
                if let (n, media) = Self.number(in: try await ask(profile, "GET", "/api/external/mappings/lookup?id_type=\(type.queryEncoded)&id_value=\(value.queryEncoded)")) {
                    next["tmdb"] = JSON(n)
                    if let media { next["media"] = .string(media) }
                }
            } catch let e as HTTPStatus where e.status == 404 {} catch { return nil }
            if known.count > 2000 { known = JSON.Object() }
            known[key] = .object(next)
            store.set(JSON.object(known).serialized, for: "pmdb.numbers")
            found = next
        }
        guard let n = found?.int("tmdb"), found?.content("media").map({ $0 == t.media }) != false else { return nil }
        var t = t
        t.tmdb = n
        return t
    }

    /// The TMDB number wherever it stands in an answer.
    static func number(in j: JSON?, depth: Int = 0) -> (Int, String?)? {
        guard let j, depth <= 4 else { return nil }
        if let a = j.array { return a.lazy.compactMap { number(in: $0, depth: depth + 1) }.first }
        guard let o = j.object else { return nil }
        for (k, v) in o where ["tmdb_id", "themoviedb_id"].contains(k.lowercased()) {
            guard let n = v.looseInt, n > 0 else { continue }
            let media = (o.content("media_type") ?? o.content("mediaType"))?.lowercased()
            return (n, media == "movie" || media == "tv" ? media : nil)
        }
        return o.lazy.compactMap { number(in: $0.1, depth: depth + 1) }.first
    }

    // MARK: Watched

    private func asked(_ t: PmdbTarget) -> String {
        var q = ["media_type=\(t.media)"]
        if let n = t.tmdb { q.append("tmdb_id=\(n)") }
        if !t.isMovie { if let s = t.season { q.append("season=\(s)") }; if let e = t.episode { q.append("episode=\(e)") } }
        if let a = t.idType, let b = t.idValue { q.append("id_type=\(a.queryEncoded)&id_value=\(b.queryEncoded)") }
        return q.joined(separator: "&")
    }

    @discardableResult
    public func mark(_ profile: String, _ t: PmdbTarget, watched: Bool) async -> Bool {
        guard await session(profile) != nil, let t = await resolved(profile, t) else { return false }
        do {
            if watched {
                // A film never has a season.
                var o: JSON.Object = ["tmdb_id": JSON(t.tmdb), "media_type": .string(t.media), "watched_at": .string(Date(timeIntervalSince1970: Double(now()) / 1000).ISO8601Format())]
                if !t.isMovie { o["season"] = JSON(t.season); o["episode"] = JSON(t.episode) }
                if let a = t.idType, let b = t.idValue { o["id_type"] = .string(a); o["id_value"] = .string(b) }
                _ = try await ask(profile, "POST", "/api/external/watched", .object(o))
            } else { _ = try await ask(profile, "DELETE", "/api/external/watched?\(asked(t))") }
            return true
        } catch {
            Log.trackers.warning("PublicMetaDB \(watched ? "watched" : "unwatched", privacy: .public) failed: \(Log.kind(error), privacy: .public)")
            return false
        }
    }

    /// A film or show ticked by hand, with the episodes meant.
    public func mark(_ profile: String, _ m: Meta, episodes: [SeasonEpisode], watched: Bool) async {
        guard await session(profile) != nil else { return }
        if m.type == "movie" { if let t = await target(m) { await mark(profile, t, watched: watched) }; return }
        for e in episodes { if let t = await target(m, episode: e) { await mark(profile, t, watched: watched) } }
    }

    /// What of a title PublicMetaDB has as watched, in the title's own numbering: the film, or which of `episodes`.
    /// Nil when it couldn't be read.
    public func seen(_ profile: String, _ m: Meta, episodes: [SeasonEpisode]) async -> (film: Bool, episodes: Set<SeasonEpisode>)? {
        guard await session(profile) != nil, let raw = await target(m), let t = await resolved(profile, raw), let n = t.tmdb else { return nil }
        var film = false, there = Set<SeasonEpisode>()
        do {
            for page in 1...25 {
                // The site need not keep to the title asked for.
                guard let o = try await ask(profile, "GET", "/api/external/watched?page=\(page)&perPage=100&\(asked(t))")?.object, let items = o.array("items") else { return nil }
                for i in items.compactMap(\.object) where i.int("tmdb_id") == n && i.content("media_type") == t.media {
                    if t.isMovie { film = true } else if let s = i.int("season"), let e = i.int("episode") { there.insert(SeasonEpisode(season: s, episode: e)) }
                }
                if items.isEmpty || page >= o.int("totalPages") ?? 1 { break }
            }
        } catch { return nil }
        guard !t.isMovie, m.id.wholeMatch(of: /(kitsu|mal|anilist|anidb):.*/) != nil else { return (film, there.intersection(episodes)) }
        var own = Set<SeasonEpisode>()
        for e in episodes { if let x = await target(m, episode: e), let a = x.season, let b = x.episode, there.contains(SeasonEpisode(season: a, episode: b)) { own.insert(e) } }
        return (film, own)
    }

    /// Marks a show dropped, takes it off the list and forgets where it was left.
    public func drop(_ profile: String, _ m: Meta) async -> Bool {
        guard m.type != "movie", let raw = await target(m), let t = await resolved(profile, raw), let n = t.tmdb else { return false }
        do {
            guard try await ask(profile, "POST", "/api/external/dropped", ["tmdb_id": JSON(n), "media_type": "tv"])?["success"]?.bool != false else { return false }
            try await put(profile, t, on: false, list: usual(profile))
            for p in try await places(profile) where p.target.tmdb == n && !p.target.isMovie { try await forget(profile, p.id) }
            return true
        } catch { return false }
    }

    // MARK: Places

    /// Everything left part-way, newest first.
    public func places(_ profile: String) async throws -> [PmdbPlace] {
        var out: [PmdbPlace] = []
        for page in 1...10 {
            guard let o = try await ask(profile, "GET", "/api/external/resume?page=\(page)&perPage=100")?.object, let items = o.array("items") else { throw PmdbFailure.read }
            out += items.compactMap { i in
                guard let i = i.object, let id = i.content("id"), let n = i.int("tmdb_id"), let media = i.content("media_type") else { return nil }
                let film = media == "movie", s = i.int("season") ?? 0, e = i.int("episode") ?? 0
                return PmdbPlace(id: id, target: PmdbTarget(tmdb: n, isMovie: film, season: film || s == 0 ? nil : s, episode: film || e == 0 ? nil : e), pos: i.int("position_ms") ?? 0,
                                 dur: i.int("runtime_ms").flatMap { $0 > 0 ? $0 : nil } ?? (film ? 6_300_000 : 2_640_000), title: i.content("title"), poster: i.content("poster"),
                                 at: (i.content("updated") ?? i.content("created")).flatMap(Self.date) ?? 0)
            }
            if items.isEmpty || page >= o.int("totalPages") ?? 1 { break }
        }
        return out.stableSorted(by: { $0.at > $1.at })
    }

    /// A place taken off Continue Watching.
    public func dismiss(_ profile: String, _ place: String) async { try? await forget(profile, place) }

    private func forget(_ profile: String, _ id: String) async throws {
        do { _ = try await ask(profile, "DELETE", "/api/external/resume/\(id.queryEncoded)") } catch let e as HTTPStatus where e.status == 404 {}
    }

    private func forget(_ profile: String, _ t: PmdbTarget) async {
        guard let t = await resolved(profile, t) else { return }
        for page in 1...3 {
            guard let o = try? await ask(profile, "GET", "/api/external/resume?page=\(page)&perPage=100")?.object, let items = o.array("items"), !items.isEmpty else { return }
            let at = items.compactMap(\.object).first { i in
                i.int("tmdb_id") == t.tmdb && i.content("media_type") == t.media && (i.int("season") ?? 0) == (t.isMovie ? 0 : t.season ?? 0) && (i.int("episode") ?? 0) == (t.isMovie ? 0 : t.episode ?? 0)
            }
            if let id = at?.content("id") { return (try? await forget(profile, id)) ?? () }
            if page >= o.int("totalPages") ?? 1 { return }
        }
    }

    /// How far a playback is, kept here first so that nothing is lost when it can't be sent; at its end, watched.
    public func left(_ profile: String, _ t: PmdbTarget, pos: Int, dur: Int, watched: Bool) async {
        guard dur > 0, await session(profile) != nil else { return }
        let w = Waiting(target: t, pos: pos, dur: dur, watched: watched, at: now())
        wait(profile, w)
        if await tell(profile, w) { wait(profile, nil, but: w) }
    }

    private func tell(_ profile: String, _ w: Waiting) async -> Bool {
        if w.watched {
            guard await mark(profile, w.target, watched: true) else { return false }
            await forget(profile, w.target)
            return true
        }
        for again in [false, true] {
            do {
                let t = w.target
                var o: JSON.Object = ["media_type": .string(t.media), "season": JSON(t.isMovie ? 0 : t.season ?? 0), "episode": JSON(t.isMovie ? 0 : t.episode ?? 0), "position_ms": JSON(w.pos), "runtime_ms": JSON(w.dur)]
                if let n = t.tmdb { o["tmdb_id"] = JSON(n) }
                if let a = t.idType, let b = t.idValue { o["id_type"] = .string(a); o["id_value"] = .string(b) }
                let answer = try await ask(profile, "POST", "/api/external/resume", .object(o))
                if answer?["action"]?.text == "completed" { await mark(profile, t, watched: true); await forget(profile, t) }
                return true
            } catch let e as HTTPStatus where e.status == 409 && !again {
                // It holds another place for the same thing.
                await forget(profile, w.target)
            } catch {
                Log.trackers.warning("PublicMetaDB place not sent: \(Log.kind(error), privacy: .public)")
                return false
            }
        }
        return false
    }

    struct Waiting: Codable, Hashable { var target: PmdbTarget; var pos: Int; var dur: Int; var watched: Bool; var at: Int }

    private static func waitingKey(_ profile: String) -> String { "pmdb.waiting.\(profile)" }

    func waiting(_ profile: String) -> [Waiting] { store.string(Self.waitingKey(profile)).flatMap { try? JSONDecoder().decode([Waiting].self, from: Data($0.utf8)) } ?? [] }

    /// Newest first, one for each thing; `but` takes away just that one, so a newer place put there meanwhile stays.
    private func wait(_ profile: String, _ w: Waiting?, but: Waiting? = nil) {
        var all = waiting(profile).filter { $0 != but && $0.target != w?.target }
        if let w { all.insert(w, at: 0) }
        if all.isEmpty { return store.remove(Self.waitingKey(profile)) }
        if let data = try? JSONEncoder().encode(Array(all.prefix(Self.mostWaiting))) { store.set(String(decoding: data, as: UTF8.self), for: Self.waitingKey(profile)) }
    }

    /// Sends what couldn't be sent before; what is a week old is let go.
    public func catchUp(_ profile: String) async {
        for w in waiting(profile).reversed() {
            if now() - w.at < Self.waitingFor, await !tell(profile, w) { return }
            wait(profile, nil, but: w)
        }
    }
}

/// When a playback's place is worth telling PublicMetaDB: when it stops, after a jump, and once a minute (scrobble-hook.ts).
public struct PlaceKeeper {
    private var savedAt = 0
    private var saved = -10_000
    private var furthest = 0
    private var seen: (pos: Int, at: Int)?
    private var done = false
    let point: Double?
    let tell: @Sendable (_ pos: Int, _ dur: Int, _ watched: Bool) -> Void
    private static let shortest = 120_000

    public init(point: Double?, tell: @escaping @Sendable (Int, Int, Bool) -> Void) { self.point = point; self.tell = tell }

    mutating func playing(_ pos: Int, _ dur: Int, now: Int) {
        let before = seen
        seen = (pos, now)
        furthest = max(furthest, pos)
        if let before {
            let moved = abs(pos - before.pos), took = max(now - before.at, 1)
            if moved > 4000, took < 1500 || Double(moved) / Double(took) > 2.5 { return save(pos, dur, now) }
        }
        if now - savedAt >= 60_000, abs(pos - saved) >= 10_000 { save(pos, dur, now) }
    }

    mutating func paused(_ pos: Int, _ dur: Int, now: Int) {
        guard seen != nil else { return }
        seen = nil
        save(pos, dur, now)
    }

    /// The video ended, or the player was left.
    mutating func finished(_ pos: Int, _ dur: Int, now: Int) { save(pos, dur, now) }

    private mutating func save(_ pos: Int, _ dur: Int, _ now: Int) {
        guard dur >= Self.shortest, !done else { return }
        let part = Double(min(max(pos, 0), dur)) / Double(dur)
        guard part >= 0.02 else { return }
        done = part >= point ?? 0.9
        (savedAt, saved) = (now, pos)
        tell(min(pos, dur), dur, done)
    }
}

extension Trackers {
    /// A sign-in kept beside the four trackers', the profile's own or the primary's.
    func signin(_ profile: String, _ key: String) -> String? { kept(source(profile, key) == "primary" ? primaryProfile ?? profile : profile, key) }

    func connectOwn(_ profile: String, _ key: String, _ value: String) {
        if source(profile, key) != "own" { setSource(profile, key, "own") }
        keep(profile, key, value)
    }

    /// Refused by its service: cleared here only, so that a newer one from another device takes its place.
    func expire(_ profile: String, _ key: String) { keep(source(profile, key) == "primary" ? primaryProfile ?? profile : profile, key, nil, quiet: true) }
}

extension Browsing {
    /// Whether TMDB has all of a show's episodes in its first season; nil where it can't be asked.
    public func inOneSeason(_ show: Int) async -> Bool? {
        guard let all = try? await tmdb.get("tv/\(show)").array("seasons") else { return nil }
        let real = all.filter { ($0["season_number"].looseInt ?? 0) > 0 && ($0["episode_count"].looseInt ?? 0) > 0 }
        return real.count == 1 && real[0]["season_number"].looseInt == 1
    }
}
