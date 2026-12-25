import Foundation

// Stremio's account API (api.strem.io), as the TV app calls it (Data.kt `Stremio`): the login, the
// library and its edits, and the addon collection. The account's key goes in the body, never in a
// URL or a log.

/// Stremio answered with an error; `message` is Stremio's own.
public struct StremioRefused: Error, Sendable, Equatable {
    public let message: String
}

/// The key and, for sealing into a profile's vault, the account it belongs to (the Mac needs both).
public struct StremioLogin: Sendable, Equatable {
    public let authKey: String
    public let user: JSON.Object?
}

public struct StremioAPI: Sendable {
    public static let api = "https://api.strem.io/api"

    private let http: HTTPClient
    private let api: String
    let now: @Sendable () -> Int
    /// Each library as it was last read, by its key: what is in it, and since when it is so.
    private let read = Locked<[String: [String: (at: String, item: LibItem?)]]>([:])

    public init(http: HTTPClient = URLSessionHTTP(), api: String = StremioAPI.api, now: @escaping @Sendable () -> Int = nowMs) {
        self.http = http; self.api = api; self.now = now
    }

    /// The `result` of a call; Stremio's `error` throws. Any status is read, as the TV app's Net.post does.
    func call(_ path: String, _ body: JSON.Object) async throws -> JSON {
        let r = try await http.send(.json("POST", "\(api)/\(path)", .object(body)))
        guard let o = r.json?.object else { throw unexpectedAnswer() }
        if let error = o["error"], error != .null {
            throw StremioRefused(message: error["message"]?.text ?? "Request failed")
        }
        return o["result"] ?? .null
    }

    public func login(email: String, password: String) async throws -> StremioLogin {
        let r = try await call("login", ["email": .string(email), "password": .string(password), "facebook": false])
        guard let key = r["authKey"]?.text else { throw unexpectedAnswer() }
        return StremioLogin(authKey: key, user: r["user"]?.object)
    }

    /// The account a key belongs to, as `login` gives it; nil when the key no longer works.
    public func user(_ authKey: String) async -> JSON.Object? {
        (try? await call("getUser", ["authKey": .string(authKey)]))?.object
    }

    /// Asks for each title's time first, and then only for those that changed since the last time.
    public func library(_ authKey: String) async throws -> [LibItem] {
        let meta = try await call("datastoreMeta", ["authKey": .string(authKey), "collection": "libraryItem"])
        guard let rows = meta.array else { throw unexpectedAnswer() }
        let all = try rows.map { row -> (id: String, at: String?) in
            guard let id = row[0]?.text else { throw unexpectedAnswer() }
            return (id, row[1]?.text)
        }
        let had = read.withLock { $0[authKey] }, new = all.filter { $0.at == nil || had?[$0.id]?.at != $0.at }
        var next = had ?? [:], found: [String: LibItem] = [:]
        if !new.isEmpty {
            let items = try await call("datastoreGet", ["authKey": .string(authKey), "collection": "libraryItem", "ids": .array(new.map { .string($0.id) }), "all": .bool(had == nil)])
            guard let list = items.array else { throw unexpectedAnswer() }
            for i in list.compactMap(LibItem.init(json:)) { found[i.id] = i }
            for r in new { next[r.id] = (r.at ?? "", found[r.id]) }
        }
        let there = Set(all.map(\.id)), kept = next.filter { there.contains($0.key) }
        read.withLock { $0[authKey] = kept }
        return all.compactMap { kept[$0.id]?.item }
    }

    /// Written from here: asked for whole the next time, whatever its time says.
    func changed(_ authKey: String, _ ids: [String]) { read.withLock { all in for id in ids { all[authKey]?[id] = nil } } }
    public func forgetLibraries() { read.withLock { $0 = [:] } }

    /// The stored library item for `id`, whole.
    func stored(_ authKey: String, _ id: String) async throws -> JSON.Object? {
        let r = try await call("datastoreGet", ["authKey": .string(authKey), "collection": "libraryItem", "ids": [.string(id)], "all": false])
        guard let list = r.array else { throw unexpectedAnswer() }
        return list.first?.object
    }

    func put(_ authKey: String, _ item: JSON.Object) async throws {
        defer { changed(authKey, [item["_id"]?.text ?? ""]) }
        _ = try await call("datastorePut", ["authKey": .string(authKey), "collection": "libraryItem", "changes": [.object(item)]])
    }

    static let blankState: JSON.Object = [
        "lastWatched": nil, "timeWatched": 0, "timeOffset": 0, "overallTimeWatched": 0, "timesWatched": 0, "flaggedWatched": 0,
        "duration": 0, "video_id": nil, "watched": nil, "lastVidReleased": nil, "noNotif": false,
    ]

    static func num(_ o: JSON.Object, _ k: String) -> Int {
        (o[k]?.text).flatMap(Double.init).map { Int(kotlin: $0) } ?? 0
    }

    /// `toBooleanStrictOrNull` on a field's text.
    static func strictBool(_ o: JSON.Object?, _ k: String) -> Bool? {
        switch o?[k]?.text { case "true": true; case "false": false; default: nil }
    }

    static func newItem(id: String, name: String, type: String, poster: String?, removed: Bool, temp: Bool, at: String, state: JSON.Object) -> JSON.Object {
        [
            "_id": .string(id), "name": .string(name), "type": .string(type == "movie" ? "movie" : "series"), "poster": JSON(poster),
            "posterShape": "poster", "removed": .bool(removed), "temp": .bool(temp), "_ctime": .string(at), "_mtime": .string(at),
            "state": .object(state),
            "behaviorHints": ["defaultVideoId": nil, "featuredVideoId": nil, "hasScheduledVideos": false],
        ]
    }

    /// Puts a change into the title's stored item (`StremioEdit`), as of now or of `edit.t`.
    /// `since`: when this playback began. A place another device has saved meanwhile, well past this one, then
    /// stays, and false says so.
    @discardableResult
    public func write(_ authKey: String, _ edit: StremioEdit, visit: StremioVisit? = nil) async throws -> Bool {
        let existing = try await stored(authKey, edit.id)
        if let visit, visit.isBehind(existing, edit) { return false }
        guard let item = edit.applied(to: existing) else { return true }
        try await put(authKey, item)
        visit?.wrote(item)
        return true
    }

    /// Saves where playback stopped (`StremioEdit.What.progress`).
    public func saveProgress(
        _ authKey: String, type: String, id: String, name: String, poster: String?, videoId: String,
        offsetMs: Int, durationMs: Int, videos: [Video]?, point: Double?
    ) async throws {
        try await write(authKey, StremioEdit(id: id, type: type, name: name, poster: poster, t: now(),
                                             what: .progress(videoId: videoId, offsetMs: offsetMs, durationMs: durationMs, videos: videos ?? [], point: point)))
    }

    /// Puts a title in the library or takes it out, as the Mac's watchlist does
    /// (`saveStremioBookmark` / `removeStremioBookmark`): a stored item keeps its progress and
    /// history; taken out, it is kept as removed + temp, like a title watched without saving it.
    public func setInLibrary(_ authKey: String, id: String, type: String, name: String, poster: String?, on: Bool) async throws {
        let at = isoOf(now())
        let item: JSON.Object
        if let existing = try await stored(authKey, id) {
            let removed = Self.strictBool(existing, "removed") ?? false
            if !on && removed { return }
            item = existing.merging(["removed": .bool(!on), "temp": .bool(!on), "_mtime": .string(at)])
        } else {
            if !on { return }
            item = Self.newItem(id: id, name: name, type: type, poster: poster, removed: false, temp: false, at: at, state: Self.blankState)
        }
        try await put(authKey, item)
    }

    /// Off Continue Watching, as the Mac's dismissal does for the cloud: the place is forgotten, the history kept.
    public func clearProgress(_ authKey: String, id: String) async throws {
        try await write(authKey, StremioEdit(id: id, type: "", name: "", poster: nil, t: now(), what: .cleared))
    }

    /// A film watched or not (markMovieWatchedStremio).
    public func setMovieWatched(_ authKey: String, id: String, name: String, poster: String?, on: Bool) async throws {
        try await write(authKey, StremioEdit(id: id, type: "movie", name: name, poster: poster, t: now(), what: .film(on)))
    }

    public func setEpisodeWatched(
        _ authKey: String, id: String, name: String, poster: String?, videos: [Video], season: Int, episode: Int, on: Bool
    ) async throws {
        try await setEpisodesWatched(authKey, id: id, name: name, poster: poster, videos: videos, [SeasonEpisode(season: season, episode: episode)], on: on)
    }

    /// Episodes ticked or unticked in the series' watched field (setEpisodesWatchedStremio).
    public func setEpisodesWatched(
        _ authKey: String, id: String, name: String, poster: String?, videos: [Video], _ episodes: [SeasonEpisode], on: Bool
    ) async throws {
        try await write(authKey, StremioEdit(id: id, type: "series", name: name, poster: poster, t: now(), what: .episodes(episodes, on, videos: videos)))
    }

    /// Forgets what was watched of a title, and leaves it in the library or out of it as it was
    /// (stremio-history.ts). Anime ids have no history in the cloud.
    public func clearHistory(_ authKey: String, id: String) async throws {
        guard let item = try await stored(authKey, id), let state = item["state"]?.object else { return }
        let cleared = state.removing(["lastWatched", "video_id", "season", "episode"]).merging([
            "timeOffset": 0, "timeWatched": 0, "overallTimeWatched": 0, "flaggedWatched": 0, "timesWatched": 0, "watched": "",
        ])
        try await put(authKey, item.merging(["state": .object(cleared), "manualWatched": false, "_mtime": .string(isoOf(now()))]))
    }

    /// The account's addon collection as Stremio keeps it: in order, each descriptor whole.
    public func addonCollection(_ authKey: String) async throws -> [JSON.Object] {
        let r = try await call("addonCollectionGet", ["authKey": .string(authKey), "update": true])
        guard let o = r.object else { throw unexpectedAnswer() }
        return (o["addons"]?.array ?? []).compactMap(\.object)
    }

    /// Writes the whole collection back, as stremio-core's AddonCollectionSet does; its order is the
    /// order addons are asked in. Never empty: Stremio would take that as every addon removed.
    public func addonCollectionSet(_ authKey: String, _ addons: [JSON.Object]) async throws {
        if addons.isEmpty { throw StremioRefused(message: "an empty addon collection") }
        _ = try await call("addonCollectionSet", ["type": "AddonCollectionSet", "authKey": .string(authKey), "addons": .array(addons.map(JSON.object))])
    }

    public func addons(_ authKey: String) async throws -> [Addon] {
        try await addonCollection(authKey).compactMap(Stremio.addonOf)
    }
}
