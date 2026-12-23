import Foundation

/// A file of a title that is at home already, as the sources list and Play know it.
public enum HeldCopy: Hashable, Sendable, Identifiable {
    case server(ServerCopy)
    case local(LocalFile)

    public var id: String {
        switch self {
        case .server(let c): c.address
        case .local(let f): f.path
        }
    }

    /// As an addon would send it, for `StreamParser` and everything that works with sources. Its
    /// address only names the copy: `ServerCopy.isAddress`.
    public var stream: AddonStream {
        switch self {
        case .server(let c): c.stream
        case .local(let f): f.stream
        }
    }

    public var parsed: ParsedStream {
        switch self {
        case .server: StreamParser.parse(stream)
        case .local(let f): f.parsed
        }
    }
}

extension ServerCopy {
    public static let addonId = "harbor-home-server"
    private static let scheme = "harbor-server://"

    /// Which copy it is and nothing of how to get to it, so it can be kept on the disk.
    public var address: String { Self.scheme + "copy?" + query([("c", connection.id), ("i", item.id), ("v", version.id)]) }

    public static func isAddress(_ url: String?) -> Bool { url?.hasPrefix(scheme) == true }

    /// The connection, the item and the version an address names.
    public static func parts(of address: String?) -> (connection: String, item: String, version: String)? {
        guard isAddress(address), let asked = address.flatMap(URLComponents.init(string:))?.queryItems else { return nil }
        func value(_ name: String) -> String? { asked.first { $0.name == name }?.value }
        guard let c = value("c"), let i = value("i"), let v = value("v") else { return nil }
        return (c, i, v)
    }

    public var filename: String { version.filename ?? label }

    /// media-server-version-badges.tsx: what the server says of the file, in the words releases use.
    public var stream: AddonStream {
        let words = [filename, version.resolution, version.videoCodec, version.videoProfile, version.hdr, version.dolbyVisionProfile == nil ? nil : "Dolby Vision",
                     version.audioCodec, version.audioProfile, version.atmos == true ? "Dolby Atmos" : nil, version.container]
        var s = AddonStream(addonId: Self.addonId, addonName: connection.name)
        s.name = words.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        s.title = s.name
        s.url = address
        var hints = AddonStream.BehaviorHints()
        hints.filename = filename
        hints.videoSize = version.sizeBytes.map(Double.init)
        hints.notWebReady = true
        s.behaviorHints = hints
        return s
    }

    /// The same with the way to the file, for a player that takes its headers from the source. Holds
    /// the server's token: never to be kept or logged.
    public func stream(playing p: ServerPlayback) -> AddonStream {
        var s = stream
        s.url = p.url
        var headers = JSON.Object()
        for (k, v) in p.headers { headers[k] = .string(v) }
        s.behaviorHints?.proxyHeaders = ["request": .object(headers)]
        return s
    }
}

extension ServerIdentity {
    /// From the ids a title goes by here: "tt123", "tmdb:tv:8".
    public init(ids: [String], season: Int? = nil, episode: Int? = nil, episodeEnd: Int? = nil) {
        self.init(season: season, episode: episode, episodeEnd: episodeEnd)
        for id in ids {
            if id.hasPrefix("tt") { imdbId = imdbId ?? id.substringBefore(":") } else if let t = Tmdb.tmdbId(id) { tmdbId = tmdbId ?? Int(t.id) }
        }
    }

    /// The id the rest of the app opens the title by.
    public func id(_ kind: ServerTitle.Kind) -> String? { imdbId ?? tmdbId.map { "tmdb:\(kind == .movie ? "movie" : "tv"):\($0)" } }
}

extension ServerProgress {
    /// Where to carry on, when the server was watched on later than this app.
    public func startMs(own: Int?) -> Int? { played || positionMs <= 5_000 || own.map { $0 >= updatedAt } ?? false ? nil : positionMs }
}

// MARK: Telling the servers (progress-sync.ts)

extension [ServerItem] {
    /// What is to be told of a film, or of each of the episodes the playing file holds.
    public func told(_ identity: ServerIdentity) -> [ServerItem] {
        let shows = Dictionary(filter { $0.kind == .series }.map { ($0.key, $0) }) { a, _ in a }
        return filter { i in
            guard i.kind == (identity.season == nil ? .movie : .episode), show(of: i, shows).title.matches(identity.title) else { return false }
            guard let span = identity.span else { return identity.season == nil }
            return i.identity.season == span.season && i.identity.episode.map { (span.episode...span.episodeEnd).contains($0) } ?? false
        }
    }
}

/// When to tell them: every quarter of a minute, on a pause, and once at the end. Trailers and
/// samples are nobody's progress.
public struct ServerReports: Sendable {
    public enum Say: Hashable, Sendable { case at, watched }

    static let least = 150_000, every = 15_000
    private let point: Double?
    private var last: Int?
    private var paused = true
    private var done = false

    public init(point: Double?) { self.point = point }

    public mutating func tick(_ positionMs: Int, _ durationMs: Int, paused: Bool, ended: Bool, now: Int) -> Say? {
        guard durationMs >= Self.least else { return nil }
        let was = self.paused
        self.paused = paused
        if ended {
            defer { done = true }
            return done ? nil : .watched
        }
        done = false
        if paused { return was ? nil : say(positionMs, durationMs) }
        if last == nil || was { last = now; return nil }
        guard now - last! >= Self.every else { return nil }
        last = now
        return .at
    }

    /// Leaving it there.
    public func left(_ positionMs: Int, _ durationMs: Int) -> Say? { done || durationMs < Self.least || positionMs <= 0 ? nil : say(positionMs, durationMs) }

    private func say(_ positionMs: Int, _ durationMs: Int) -> Say { positionFinished(timeOffset: positionMs, duration: durationMs, point: point) ? .watched : .at }
}
