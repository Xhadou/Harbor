import Foundation

// Plex, Jellyfin and Emby servers as the current app keeps them (media-server/types.ts, quality.ts).

public enum ServerProvider: String, Codable, Sendable, CaseIterable {
    case jellyfin, emby, plex

    public var label: String {
        switch self {
        case .jellyfin: "Jellyfin"
        case .emby: "Emby"
        case .plex: "Plex"
        }
    }

    var defaultPort: Int { self == .plex ? 32400 : 8096 }
    public var addressHint: String {
        switch self {
        case .jellyfin: "home.local:8096"
        case .emby: "emby.local:8096"
        case .plex: "plex.local:32400"
        }
    }
}

/// The most a server is asked to send.
public enum ServerQuality: String, Codable, Sendable, CaseIterable {
    case original, uhd40 = "4k-40", fhd20 = "1080p-20", fhd12 = "1080p-12", hd4 = "720p-4", sd2 = "480p-2", low = "360p-0.7"

    public var label: String {
        switch self {
        case .original: trKey("Original")
        case .uhd40: "4K · 40 Mbps"
        case .fhd20: "1080p · 20 Mbps"
        case .fhd12: "1080p · 12 Mbps"
        case .hd4: "720p · 4 Mbps"
        case .sd2: "480p · 2 Mbps"
        case .low: "360p · 0.7 Mbps"
        }
    }

    struct Limit { var width: Int, height: Int, kbps: Int }

    var limit: Limit? {
        switch self {
        case .original: nil
        case .uhd40: Limit(width: 3840, height: 2160, kbps: 40_000)
        case .fhd20: Limit(width: 1920, height: 1080, kbps: 20_000)
        case .fhd12: Limit(width: 1920, height: 1080, kbps: 12_000)
        case .hd4: Limit(width: 1280, height: 720, kbps: 4_000)
        case .sd2: Limit(width: 854, height: 480, kbps: 2_000)
        case .low: Limit(width: 640, height: 360, kbps: 700)
        }
    }

    /// Whether the file can be sent as it is. What the server didn't say isn't held against it.
    func fits(_ v: ServerVersion) -> Bool {
        guard let limit else { return true }
        return (v.height ?? 0) <= limit.height && (v.bitrateKbps ?? 0) <= limit.kbps
    }

    /// The preset a connection made before there were presets meant by its bitrate.
    static func from(legacyKbps: Int) -> ServerQuality {
        allCases.reversed().first { $0.limit.map { legacyKbps <= $0.kbps } ?? false } ?? .original
    }
}

public struct ServerIdentity: Codable, Hashable, Sendable {
    public var tmdbId: Int?
    public var imdbId: String?
    public var tvdbId: Int?
    public var season: Int?
    public var episode: Int?
    public var episodeEnd: Int?

    public init(tmdbId: Int? = nil, imdbId: String? = nil, tvdbId: Int? = nil, season: Int? = nil, episode: Int? = nil, episodeEnd: Int? = nil) {
        self.tmdbId = tmdbId; self.imdbId = imdbId; self.tvdbId = tvdbId
        self.season = season; self.episode = episode; self.episodeEnd = episodeEnd
    }

    /// The film or show alone, without the episode.
    public var title: ServerIdentity { ServerIdentity(tmdbId: tmdbId, imdbId: imdbId, tvdbId: tvdbId) }
    public var isKnown: Bool { tmdbId != nil || imdbId != nil || tvdbId != nil }

    /// Any id in common; both must then speak of the same episode, or of none.
    public func matches(_ o: ServerIdentity) -> Bool {
        guard (tmdbId != nil && tmdbId == o.tmdbId) || (imdbId != nil && imdbId == o.imdbId) || (tvdbId != nil && tvdbId == o.tvdbId) else { return false }
        return season == o.season && episode == o.episode
    }

    public var span: EpisodeSpan? {
        guard let season, let episode else { return nil }
        return EpisodeSpan(season: season, episode: episode, episodeEnd: max(episodeEnd ?? episode, episode))
    }
}

public struct ServerLibrary: Hashable, Sendable, Identifiable {
    public enum Kind: String, Sendable { case movie, series, mixed }
    public var id: String
    public var name: String
    public var kind: Kind
}

/// A set of films a server keeps together (a box set).
public struct ServerCollection: Hashable, Sendable, Identifiable {
    public var connectionId: String
    public var serverId: String
    public var name: String
    public var childCount: Int?
    /// Its picture, from the server's address.
    public var posterPath: String?
    public var id: String { "\(connectionId):\(serverId)" }
}

public struct ServerSubtitle: Codable, Hashable, Sendable {
    public var id: String
    public var language: String?
    public var title: String?
    public var url: String?
    public var index: Int?
    public var codec: String?
}

/// One file of a title.
public struct ServerVersion: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String?
    public var filename: String?
    public var season: Int?
    public var episode: Int?
    public var episodeEnd: Int?
    public var container: String?
    public var videoCodec: String?
    public var audioCodec: String?
    public var resolution: String?
    public var width: Int?
    public var height: Int?
    public var videoProfile: String?
    public var hdr: String?
    public var dolbyVisionProfile: String?
    public var audioProfile: String?
    public var atmos: Bool?
    public var channels: Int?
    public var bitrateKbps: Int?
    public var sizeBytes: Int?
    public var edition: String?
    public var runtimeMs: Int?
    public var directPlayable = true
    public var subtitles: [ServerSubtitle]?

    public init(id: String) { self.id = id }

    var span: EpisodeSpan? {
        guard let season, let episode else { return nil }
        return EpisodeSpan(season: season, episode: episode, episodeEnd: max(episodeEnd ?? episode, episode))
    }

    mutating func take(_ span: EpisodeSpan?) { season = span?.season; episode = span?.episode; episodeEnd = span?.episodeEnd }
}

public struct ServerProgress: Codable, Hashable, Sendable {
    public var positionMs: Int
    public var durationMs: Int?
    public var played: Bool
    public var updatedAt: Int

    public init(positionMs: Int, durationMs: Int?, played: Bool, updatedAt: Int) {
        self.positionMs = positionMs; self.durationMs = durationMs; self.played = played; self.updatedAt = updatedAt
    }
}

/// A film, show, season or episode as one server has it.
public struct ServerItem: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable { case movie, series, season, episode }

    public var id: String
    public var connectionId: String
    public var libraryId: String
    public var libraryName: String?
    public var parentId: String?
    public var kind: Kind
    public var title: String
    public var year: Int?
    public var identity: ServerIdentity
    public var versions: [ServerVersion]
    public var posterPath: String?
    public var progress: ServerProgress?
    public var addedAt: Int?
    public var genres: [String]?
    public var rating: Double?
    public var runtimeMs: Int?
    public var updatedAt: Int

    public init(id: String, connectionId: String, libraryId: String, kind: Kind, title: String, year: Int? = nil,
                identity: ServerIdentity = ServerIdentity(), versions: [ServerVersion] = [], parentId: String? = nil, updatedAt: Int = 0) {
        self.id = id; self.connectionId = connectionId; self.libraryId = libraryId; self.kind = kind; self.title = title
        self.year = year; self.identity = identity; self.versions = versions; self.parentId = parentId; self.updatedAt = updatedAt
    }

    public var key: String { "\(connectionId):\(id)" }
}

/// What to give the player for one version.
public struct ServerPlayback: Hashable, Sendable {
    public var url: String
    public var headers: [String: String]
    public var direct: Bool
    public var versionId: String
    public var quality: ServerQuality
    public var subtitles: [ServerSubtitle]
    /// The conversion on the server, to be ended when the player leaves.
    public var sessionId: String?
}

/// The way to a file on a server. Holds its token: never to be kept or logged.
public struct ServerFile: Hashable, Sendable {
    public var url: String
    public var headers: [String: String]
}

public struct ServerPage: Sendable {
    public var items: [ServerItem]
    public var cursor: String?
    public var processed: Int
    public var total: Int
}

public struct ServerSignIn: Hashable, Sendable {
    public var userId: String
    public var userName: String?
    public var token: String
}

public enum ServerError: Error, Hashable, Sendable {
    case status(Int)
    /// It wants to be asked elsewhere: not followed, since the sign-in would go along.
    case redirect
    case certificate
    case unreachable
    case notAnAddress
    case outsideAddress
    case unexpectedAnswer
    case noVersion
    case conversionOff
    case notFound
    case expired
    case changed

    #if os(iOS)
    private static let untrusted = trKey("The server's certificate isn't trusted by this device.")
    #else
    private static let untrusted = trKey("The server's certificate isn't trusted by this Mac.")
    #endif

    /// For the screen: never holds an address or a token.
    public var words: String {
        switch self {
        case .status(401), .status(403): trKey("The server didn't accept this sign-in.")
        case .status: trKey("Media server request failed ({status})")
        case .redirect: trKey("The server sends Harbor to another address. Enter that address instead.")
        case .certificate: Self.untrusted
        case .unreachable, .notFound, .notAnAddress, .outsideAddress: trKey("Could not find a media server at that address")
        case .unexpectedAnswer: trKey("The server's answer couldn't be read.")
        case .noVersion: trKey("No playable media version")
        case .conversionOff: trKey("Transcoding is disabled for this server. Choose Original quality.")
        case .expired: trKey("Plex sign-in expired. Try again.")
        case .changed: trKey("This home-server copy is no longer available.")
        }
    }

    public var text: String {
        if case .status(let s) = self { return Words.current.text(words, ["status": s]) }
        return Words.current.text(words)
    }

    static func of(_ e: Error) -> ServerError { e as? ServerError ?? .unreachable }
}
