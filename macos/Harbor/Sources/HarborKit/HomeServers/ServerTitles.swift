import Foundation

/// A film or show on the profile's servers, whichever of them have it (selectors.ts).
public struct ServerTitle: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case movie, series }

    public var id: String
    public var kind: Kind
    public var identity: ServerIdentity
    public var name: String
    public var year: Int?
    public var itemKeys: [String] = []
    public var connections: [String] = []
    public var libraries: Set<String> = []
    public var episodes = 0
    public var versions = 0
    /// Its picture on the server that has one.
    public var posterPath: String?
    public var posterConnection: String?
    public var addedAt: Int?
    public var genres: [String] = []
    public var rating: Double?
    public var runtimeMs: Int?
    public var progress: ServerProgress?

    public var isKnown: Bool { identity.isKnown }

    static func key(_ i: ServerIdentity, _ kind: Kind) -> String? {
        if let t = i.tmdbId { return "tmdb:\(kind == .movie ? "movie" : "tv"):\(t)" }
        if let t = i.imdbId { return "imdb:\(kind.rawValue):\(t.lowercased())" }
        return i.tvdbId.map { "tvdb:\(kind.rawValue):\($0)" }
    }

    public static func group(_ items: [ServerItem]) -> [ServerTitle] {
        let shows = Dictionary(items.filter { $0.kind == .series }.map { ($0.key, $0) }) { a, _ in a }
        var out: [ServerTitle] = [], at: [String: Int] = [:], files: [Set<String>] = []
        for item in items where item.kind != .season {
            let kind: Kind = item.kind == .movie ? .movie : .series
            let show = item.kind == .episode ? item.parentId.flatMap { shows["\(item.connectionId):\($0)"] } : nil
            let of = show ?? item
            // A stray episode without a show or an id can't be placed.
            if item.kind == .episode, show == nil, key(item.identity, kind) == nil { continue }
            let key = key(of.identity, kind) ?? "\(kind.rawValue):unmatched:\(of.title.trimmingCharacters(in: .whitespaces).lowercased()):\(of.year.map(String.init) ?? "")"
            let i: Int
            if let known = at[key] { i = known } else {
                i = out.count
                at[key] = i
                files.append([])
                out.append(ServerTitle(id: key, kind: kind, identity: of.identity.title, name: of.title, year: of.year))
            }
            if out[i].posterPath == nil, let p = item.posterPath, item.kind != .episode { out[i].posterPath = p; out[i].posterConnection = item.connectionId }
            if item.kind != .episode {
                if out[i].genres.isEmpty { out[i].genres = item.genres ?? [] }
                out[i].rating = out[i].rating ?? item.rating
                out[i].runtimeMs = out[i].runtimeMs ?? item.runtimeMs
            }
            out[i].itemKeys.append(item.key)
            if !out[i].connections.contains(item.connectionId) { out[i].connections.append(item.connectionId) }
            out[i].libraries.insert("\(item.connectionId):\(item.libraryId)")
            if item.kind == .episode { out[i].episodes += 1 }
            for v in item.versions { files[i].insert("\(item.key):\(v.id)") }
            out[i].versions = files[i].count
            if let a = item.addedAt { out[i].addedAt = max(out[i].addedAt ?? 0, a) }
            if let p = item.progress, p.updatedAt > (out[i].progress?.updatedAt ?? 0) { out[i].progress = p }
        }
        return out
    }
}

/// One file on a server that can be played for a title.
public struct ServerCopy: Hashable, Sendable, Identifiable {
    public var connection: ServerConnection
    public var item: ServerItem
    public var version: ServerVersion
    public var id: String { "\(item.key):\(version.id)" }
    public var label: String { version.name ?? item.title }
}

extension [ServerItem] {
    func show(of item: ServerItem, _ shows: [String: ServerItem]) -> ServerIdentity {
        (item.kind == .episode ? item.parentId.flatMap { shows["\(item.connectionId):\($0)"] }?.identity : nil) ?? item.identity
    }

    /// The items that are this film, or this episode of the show, with only the files that hold it.
    /// Where a server has the episode itself, a longer file that only covers it is left out.
    public func matching(_ identity: ServerIdentity) -> [ServerItem] {
        let shows = Dictionary(filter { $0.kind == .series }.map { ($0.key, $0) }) { a, _ in a }
        let title = identity.title
        let here = filter { $0.kind == (identity.season == nil ? .movie : .episode) && show(of: $0, shows).title.matches(title) }
        guard let season = identity.season, let episode = identity.episode else { return identity.season == nil ? here : [] }
        func exact(_ i: ServerItem) -> Bool { i.identity.season == season && i.identity.episode == episode }
        func covers(_ s: EpisodeSpan?) -> Bool { s?.contains(season: season, episode: episode) ?? false }
        let have = Set(here.filter(exact).map(\.connectionId))
        var seen = Set<String>()
        return here.compactMap { item in
            guard have.contains(item.connectionId) ? exact(item) : covers(item.identity.span) || item.versions.contains(where: { covers($0.span) }) else { return nil }
            var out = item
            out.versions = item.versions.filter { v in
                (v.episode == nil ? exact(item) || covers(item.identity.span) : covers(v.span)) && seen.insert("\(item.connectionId):\(v.filename ?? v.id)").inserted
            }
            return out.versions.isEmpty ? nil : out
        }
    }

    /// Every episode of a show, each file once.
    public func episodes(of identity: ServerIdentity) -> [ServerItem] {
        let shows = Dictionary(filter { $0.kind == .series }.map { ($0.key, $0) }) { a, _ in a }
        var best: [String: (item: ServerItem, named: Bool)] = [:], order: [String] = []
        for item in self where item.kind == .episode && show(of: item, shows).title.matches(identity.title) {
            let v = item.versions.first
            let key = "\(item.connectionId):\((v?.filename ?? v?.id ?? item.id).lowercased())"
            // A file of two episodes stands under both; it is listed as the one its name begins with.
            let named = v?.season != nil && v?.season == item.identity.season && v?.episode == item.identity.episode
            if best[key] == nil { order.append(key) }
            if best[key].map({ named && !$0.named }) ?? true { best[key] = (item, named) }
        }
        return order.compactMap { best[$0]?.item }
    }

    /// Each file once, from servers that are switched on.
    public func copies(_ connections: [ServerConnection]) -> [ServerCopy] {
        let by = Dictionary(connections.filter(\.enabled).map { ($0.id, $0) }) { a, _ in a }
        var seen = Set<String>()
        return flatMap { item -> [ServerCopy] in
            guard let c = by[item.connectionId] else { return [] }
            return item.versions.filter { seen.insert("\(item.connectionId):\($0.filename ?? $0.id)").inserted }.map { ServerCopy(connection: c, item: item, version: $0) }
        }
    }
}

/// Where Play looks first (playback-policy.ts).
public enum PlaybackPlace: String, Sendable, CaseIterable {
    case ask, online, local, homeServer = "home-server"

    public static let field = "playbackSourcePreference"

    /// As the current app reads it: what was chosen before there were servers, and "ask" from when
    /// it was the default, count as online.
    public init(settings: JSON.Object?) {
        guard let s = settings, s.bool("_playbackSourcePreferenceV1") == true else {
            self = settings?.string("localPlaybackMode") == "local" ? .local : .online
            return
        }
        let on = s.string(Self.field).flatMap(PlaybackPlace.init) ?? .online
        self = on == .ask && s.bool("_playbackSourcePreferenceV2") != true ? .online : on
    }

    /// With the marks that say it was chosen, not left over.
    public var changes: [String: JSON?] {
        [Self.field: .string(rawValue), "_playbackSourcePreferenceV1": true, "_playbackSourcePreferenceV2": true]
    }

    public enum Decision: Hashable, Sendable {
        case online, local, server(ServerCopy)
        case choose
    }

    /// `preferred`: the one server to use where several have it.
    public func decide(local: Int, copies: [ServerCopy], preferred: String?) -> Decision {
        if self == .online || (local == 0 && copies.isEmpty) { return .online }
        switch self {
        case .online: return .online
        case .ask: return .choose
        case .local: return local > 0 ? .local : .choose
        case .homeServer:
            let mine = preferred.map { p in copies.filter { $0.connection.id == p } } ?? copies
            return mine.count == 1 ? .server(mine[0]) : .choose
        }
    }
}
