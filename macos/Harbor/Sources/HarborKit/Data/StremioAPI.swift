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
    private let now: @Sendable () -> Int

    public init(http: HTTPClient = URLSessionHTTP(), api: String = StremioAPI.api, now: @escaping @Sendable () -> Int = nowMs) {
        self.http = http; self.api = api; self.now = now
    }

    /// The `result` of a call; Stremio's `error` throws. Any status is read, as the TV app's Net.post does.
    private func call(_ path: String, _ body: JSON.Object) async throws -> JSON {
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

    public func library(_ authKey: String) async throws -> [LibItem] {
        let meta = try await call("datastoreMeta", ["authKey": .string(authKey), "collection": "libraryItem"])
        guard let rows = meta.array else { throw unexpectedAnswer() }
        let ids = try rows.map { row -> JSON in
            guard let id = row[0]?.text else { throw unexpectedAnswer() }
            return .string(id)
        }
        if ids.isEmpty { return [] }
        let items = try await call("datastoreGet", ["authKey": .string(authKey), "collection": "libraryItem", "ids": .array(ids), "all": true])
        guard let list = items.array else { throw unexpectedAnswer() }
        return list.compactMap(LibItem.init(json:))
    }

    /// The stored library item for `id`, whole.
    private func stored(_ authKey: String, _ id: String) async throws -> JSON.Object? {
        let r = try await call("datastoreGet", ["authKey": .string(authKey), "collection": "libraryItem", "ids": [.string(id)], "all": false])
        guard let list = r.array else { throw unexpectedAnswer() }
        return list.first?.object
    }

    private func put(_ authKey: String, _ item: JSON.Object) async throws {
        _ = try await call("datastorePut", ["authKey": .string(authKey), "collection": "libraryItem", "changes": [.object(item)]])
    }

    /// A replay restarts the count (stremio-core constants.rs).
    private static let rewatchResumeMs = 45_000

    static let blankState: JSON.Object = [
        "lastWatched": nil, "timeWatched": 0, "timeOffset": 0, "overallTimeWatched": 0, "timesWatched": 0, "flaggedWatched": 0,
        "duration": 0, "video_id": nil, "watched": nil, "lastVidReleased": nil, "noNotif": false,
    ]

    private static func num(_ o: JSON.Object, _ k: String) -> Int {
        (o[k]?.text).flatMap(Double.init).map { Int(kotlin: $0) } ?? 0
    }

    /// `toBooleanStrictOrNull` on a field's text.
    private static func strictBool(_ o: JSON.Object?, _ k: String) -> Bool? {
        switch o?[k]?.text { case "true": true; case "false": false; default: nil }
    }

    private static func newItem(id: String, name: String, type: String, poster: String?, removed: Bool, temp: Bool, at: String, state: JSON.Object) -> JSON.Object {
        [
            "_id": .string(id), "name": .string(name), "type": .string(type == "movie" ? "movie" : "series"), "poster": JSON(poster),
            "posterShape": "poster", "removed": .bool(removed), "temp": .bool(temp), "_ctime": .string(at), "_mtime": .string(at),
            "state": .object(state),
            "behaviorHints": ["defaultVideoId": nil, "featuredVideoId": nil, "hasScheduledVideos": false],
        ]
    }

    /// Saves where playback stopped, with the Mac's rules (use-stremio-sync.ts, after
    /// stremio-core): past 70% the video counts as watched once (timesWatched, flaggedWatched)
    /// and a series episode is ticked in the item's watched field when `videos` is the series'
    /// episode list. Edits the stored library item when there is one, so fields this app does
    /// not model survive, and keeps its library membership: playing a title never adds it.
    /// With a watched `point` chosen, that is the one mark for both watched and finished.
    public func saveProgress(
        _ authKey: String, type: String, id: String, name: String, poster: String?, videoId: String,
        offsetMs: Int, durationMs: Int, videos: [Video]?, point: Double?
    ) async throws {
        let at = isoOf(now())
        let existing = try await stored(authKey, id)
        let old = existing?["state"]?.object ?? JSON.Object()
        let ratio = durationMs > 0 ? Double(offsetMs) / Double(durationMs) : 0
        let series = type != "movie"
        let prevVideo = old["video_id"]?.text
        let videoChanged = prevVideo != nil && prevVideo != videoId
        let nowFlagged = countsAsWatched(offsetMs: offsetMs, durationMs: durationMs, point: point)
        let meaningfulResume = offsetMs >= Self.rewatchResumeMs && ratio < (point ?? cwWatchedRatio)
        let prevFlagged = videoChanged || meaningfulResume ? 0 : Self.num(old, "flaggedWatched")
        let timesWatched = nowFlagged && prevFlagged == 0 ? Self.num(old, "timesWatched") + 1 : Self.num(old, "timesWatched")
        let watched = old["watched"]?.text.flatMap { $0.isEmpty ? nil : $0 }
        // Anime ids keep their marks off the cloud, as on the Mac.
        let ticked = nowFlagged && series && id.startsWith("tt") && !(videos ?? []).isEmpty
            ? WatchedBits.withWatched(watched, videos!, videoId: videoId) : nil
        var state = Self.blankState.merging(old)
        state = state.merging([
            "lastWatched": .string(at),
            "timeOffset": JSON(positionFinished(timeOffset: offsetMs, duration: durationMs, point: point) ? 0 : offsetMs),
            "duration": JSON(durationMs),
            "video_id": .string(videoId),
            "timeWatched": JSON(offsetMs),
            "overallTimeWatched": JSON(Self.num(old, "overallTimeWatched") + (videoChanged ? Self.num(old, "timeWatched") : 0)),
            "timesWatched": JSON(timesWatched),
            "flaggedWatched": JSON(nowFlagged ? 1 : prevFlagged),
            "watched": JSON(ticked ?? watched),
        ])
        // A title outside the library is kept as removed + temp, which Continue Watching still
        // shows; one that was never finished stays out of the library (the Mac's rule).
        var removed = Self.strictBool(existing, "removed") ?? true
        var temp = Self.strictBool(existing, "temp") ?? true
        if temp && timesWatched == 0 { removed = true }
        if removed { temp = true }
        let item = existing.map {
            $0.merging(["removed": .bool(removed), "temp": .bool(temp), "_mtime": .string(at), "state": .object(state)])
        } ?? Self.newItem(id: id, name: name, type: series ? "series" : "movie", poster: poster, removed: removed, temp: temp, at: at, state: state)
        try await put(authKey, item)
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

    /// Edits a title's stored library item: `change` gets its state and gives the fields to set.
    /// A title not stored yet is kept as removed + temp, so marking it doesn't put it in the
    /// library (the Mac's putWithState). Nothing is written when `change` gives nil.
    private func editState(
        _ authKey: String, id: String, type: String, name: String, poster: String?, create: Bool,
        change: (JSON.Object) -> JSON.Object?
    ) async throws {
        let at = isoOf(now())
        let existing = try await stored(authKey, id)
        if existing == nil && !create { return }
        let old = Self.blankState.merging(existing?["state"]?.object ?? JSON.Object())
        guard let set = change(old) else { return }
        let state = old.merging(set)
        let item = existing.map { $0.merging(["_mtime": .string(at), "state": .object(state)]) }
            ?? Self.newItem(id: id, name: name, type: type, poster: poster, removed: true, temp: true, at: at, state: state)
        try await put(authKey, item)
    }

    /// Off Continue Watching, as the Mac's dismissal does for the cloud: the place is forgotten, the history kept.
    public func clearProgress(_ authKey: String, id: String) async throws {
        try await editState(authKey, id: id, type: "", name: "", poster: nil, create: false) { _ in ["timeOffset": 0] }
    }

    /// A film watched or not (markMovieWatchedStremio). Marked watched, its place is forgotten
    /// too: a card built from saved progress alone would otherwise stay on Continue Watching.
    public func setMovieWatched(_ authKey: String, id: String, name: String, poster: String?, on: Bool) async throws {
        try await editState(authKey, id: id, type: "movie", name: name, poster: poster, create: on) { old in
            var set: JSON.Object = ["flaggedWatched": JSON(on ? 1 : 0), "timesWatched": JSON(on ? max(1, Self.num(old, "timesWatched")) : 0)]
            if on { set["timeOffset"] = 0 }
            return set
        }
    }

    public func setEpisodeWatched(
        _ authKey: String, id: String, name: String, poster: String?, videos: [Video], season: Int, episode: Int, on: Bool
    ) async throws {
        try await setEpisodesWatched(authKey, id: id, name: name, poster: poster, videos: videos, [SeasonEpisode(season: season, episode: episode)], on: on)
    }

    /// Episodes ticked or unticked in the series' watched field (setEpisodesWatchedStremio).
    /// The tick is not written when the stored field can't be lined up with `videos`. Ticked, an
    /// episode the saved place belongs to forgets it, so its card leaves Continue Watching.
    public func setEpisodesWatched(
        _ authKey: String, id: String, name: String, poster: String?, videos: [Video], _ episodes: [SeasonEpisode], on: Bool
    ) async throws {
        try await editState(authKey, id: id, type: "series", name: name, poster: poster, create: on) { old in
            var set = JSON.Object()
            let field = old["watched"]?.text.flatMap { $0.isEmpty ? nil : $0 }
            if var keys = WatchedBits.decode(field, videos, strict: true) {
                let had = keys, these = episodes.map { "\($0.season):\($0.episode)" }
                if on { keys.formUnion(these) } else { keys.subtract(these) }
                if keys != had, let encoded = WatchedBits.encode(keys, videos) { set["watched"] = .string(encoded) }
            }
            let saved = seasonEpisode(id, old["video_id"]?.text)
            if on, let saved, episodes.contains(saved), (old["timeOffset"]?.text.flatMap(Double.init) ?? 0) > 0 {
                set["timeOffset"] = 0
            }
            return set.isEmpty ? nil : set
        }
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
