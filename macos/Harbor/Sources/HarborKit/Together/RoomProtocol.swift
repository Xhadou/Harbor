import Foundation

// What Harbor's watch-party relay carries (src/lib/together/protocol.ts and src-tauri/relay/worker.js):
// a room of people, one of them the host, whose playback the others follow. All times are
// milliseconds since 1970; on the wire they are the relay's, in the app this Mac's.

public enum RoomProtocol {
    /// Says an invite's host will also name its source.
    public static let version = 2
    /// The relay that knows who is loading and holds a dropped person's place.
    public static let statusRelay = 12
    /// The relay that passes reactions and everyone's distance from the host.
    public static let socialRelay = 13
    /// Below this a relay of one's own is too old for this app.
    public static let neededRelay = 11
    /// The reactions the relay lets through.
    public static let reactions = ["😂", "😮", "😍", "😢", "🔥", "👏", "💀", "👍"]
}

public enum RoomCode {
    /// Without the letters and digits people mix up.
    static let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    public static let length = 6

    public static func make() -> String { String((0..<length).map { _ in alphabet.randomElement()! }) }

    public static func tidy(_ typed: String) -> String {
        String(typed.uppercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }.prefix(length))
    }
}

public struct RoomPerson: Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var joinedAt: Double
    /// Their player has the film open.
    public var ready: Bool
    public var avatar: String?
    public var color: String?
    /// Their connection dropped and the room keeps their place.
    public var away: Bool

    public init(id: String, name: String, joinedAt: Double = 0, ready: Bool = false, avatar: String? = nil, color: String? = nil, away: Bool = false) {
        self.id = id; self.name = name; self.joinedAt = joinedAt; self.ready = ready
        self.avatar = avatar; self.color = color; self.away = away
    }

    init?(_ v: JSON?) {
        guard let o = v?.object, let id = o["id"]?.string else { return nil }
        self.init(id: id, name: o["name"]?.string ?? "", joinedAt: o["joinedAt"]?.double ?? 0, ready: o["ready"]?.bool ?? false,
                  avatar: o["avatar"]?.string, color: o["color"]?.string, away: o["away"]?.bool ?? false)
    }
}

/// An episode as the room names it. Anime carries other numberings beside its own, passed on as they came.
public struct RoomEpisode: Hashable, Sendable {
    public var season: Int
    public var episode: Int
    public var name: String?
    public var imdbSeason: Int?
    public var imdbEpisode: Int?
    /// The id its streams go by, where the numbers don't say it.
    public var streamId: String?

    public init(season: Int, episode: Int, name: String? = nil, streamId: String? = nil) {
        self.season = season; self.episode = episode; self.name = name; self.streamId = streamId
    }

    init?(_ v: JSON?) {
        guard let o = v?.object, let s = o["season"]?.int, let e = o["episode"]?.int else { return nil }
        self.init(season: s, episode: e, name: o["name"]?.string, streamId: o["kitsuStreamId"]?.string)
        imdbSeason = o["imdbSeason"]?.int
        imdbEpisode = o["imdbEpisode"]?.int
    }

    var json: JSON {
        var o = JSON.Object([("season", JSON(season)), ("episode", JSON(episode))])
        if let name { o["name"] = .string(name) }
        if let streamId { o["kitsuStreamId"] = .string(streamId) }
        if let imdbSeason { o["imdbSeason"] = JSON(imdbSeason) }
        if let imdbEpisode { o["imdbEpisode"] = JSON(imdbEpisode) }
        return .object(o)
    }

    /// The numbers people know it by.
    public var shown: (season: Int, episode: Int) { (imdbSeason ?? season, imdbEpisode ?? episode) }
}

/// The host's source, in what another viewer can find the same one by. Never its address.
public struct RoomSource: Hashable, Sendable {
    public var title: String?
    public var resolution: String?
    public var sizeBytes: Double?
    public var infoHash: String?
    public var fileIdx: Int?
    public var durationSec: Double?

    public init(title: String? = nil, resolution: String? = nil, sizeBytes: Double? = nil, infoHash: String? = nil, fileIdx: Int? = nil, durationSec: Double? = nil) {
        self.title = title; self.resolution = resolution; self.sizeBytes = sizeBytes
        self.infoHash = infoHash; self.fileIdx = fileIdx; self.durationSec = durationSec
    }

    init?(_ v: JSON?) {
        guard let o = v?.object else { return nil }
        self.init(title: o["title"]?.string, resolution: o["resolution"]?.string, sizeBytes: o["sizeBytes"]?.double,
                  infoHash: o["infoHash"]?.string?.lowercased(), fileIdx: o["fileIdx"]?.int, durationSec: o["durationSec"]?.double)
    }

    var json: JSON {
        var o = JSON.Object()
        if let title { o["title"] = .string(title) }
        if let resolution { o["resolution"] = .string(resolution) }
        if let sizeBytes { o["sizeBytes"] = JSON(sizeBytes) }
        if let infoHash { o["infoHash"] = .string(infoHash) }
        if let fileIdx { o["fileIdx"] = JSON(fileIdx) }
        if let durationSec { o["durationSec"] = JSON(durationSec) }
        return .object(o)
    }
}

public enum RoomAction: String, Hashable, Sendable { case play, pause, seek }

/// A change someone made on purpose; `id` grows with each one of a host's.
public struct RoomCause: Hashable, Sendable {
    public var by: String
    public var action: RoomAction
    public var id: Double
    public init(by: String, action: RoomAction, id: Double) { self.by = by; self.action = action; self.id = id }

    init?(_ v: JSON?) {
        guard let o = v?.object, let by = o["by"]?.string, let a = o["action"]?.string.flatMap(RoomAction.init(rawValue:)), let id = o["id"]?.double else { return nil }
        self.init(by: by, action: a, id: id)
    }
}

/// What the room watches, apart from where it is in it.
public struct RoomFilm: Hashable, Sendable {
    public var id: String
    public var title: String?
    public var episode: RoomEpisode?
    public var poster: String?

    public init(id: String, title: String?, episode: RoomEpisode? = nil, poster: String? = nil) {
        self.id = id; self.title = title; self.episode = episode; self.poster = poster
    }

    public var key: String { RoomFilm.key(id, episode) }
    static func key(_ id: String, _ e: RoomEpisode?) -> String { "\(id)|\(e.map { "\($0.season)" } ?? "")|\(e.map { "\($0.episode)" } ?? "")" }
}

/// Where the host is: the room's shared timeline.
public struct RoomState: Hashable, Sendable {
    public var film: RoomFilm?
    public var position: Double
    public var playing: Bool
    public var speed: Double?
    public var source: RoomSource?
    public var guestPick: Bool
    /// The host waits for data. Nil from hosts older than this report.
    public var buffering: Bool?
    /// When the host read its position.
    public var sampledAt: Double?
    /// Playback starts at this moment.
    public var playAt: Double?
    /// The room is to pause for anyone whose connection drops.
    public var waitOnDrop: Bool
    public var hostOnly: Bool
    public var cause: RoomCause?
    public var updatedAt: Double
    public var updatedBy: String

    public init(film: RoomFilm?, position: Double = 0, playing: Bool = false, speed: Double? = nil, source: RoomSource? = nil, guestPick: Bool = false,
                buffering: Bool? = nil, sampledAt: Double? = nil, playAt: Double? = nil, waitOnDrop: Bool = false, hostOnly: Bool = false,
                cause: RoomCause? = nil, updatedAt: Double = 0, updatedBy: String = "") {
        self.film = film; self.position = position; self.playing = playing; self.speed = speed; self.source = source; self.guestPick = guestPick
        self.buffering = buffering; self.sampledAt = sampledAt; self.playAt = playAt; self.waitOnDrop = waitOnDrop; self.hostOnly = hostOnly
        self.cause = cause; self.updatedAt = updatedAt; self.updatedBy = updatedBy
    }

    init?(_ v: JSON?) {
        guard let o = v?.object else { return nil }
        let film = o["mediaId"]?.string.map { RoomFilm(id: $0, title: o["mediaTitle"]?.string, episode: RoomEpisode(o["episode"]), poster: o["posterUrl"]?.string) }
        self.init(film: film, position: o["positionSeconds"]?.double ?? 0, playing: o["playing"]?.bool ?? false, speed: o["speed"]?.double,
                  source: RoomSource(o["source"]), guestPick: o["guestPick"]?.bool ?? false, buffering: o["buffering"]?.bool,
                  sampledAt: o["sampledAt"]?.double, playAt: o["playAt"]?.double, waitOnDrop: o["waitOnDrop"]?.bool ?? false,
                  hostOnly: o["hostOnly"]?.bool ?? false, cause: RoomCause(o["cause"]), updatedAt: o["updatedAt"]?.double ?? 0,
                  updatedBy: o["updatedBy"]?.string ?? "")
    }

    var json: JSON {
        var o = JSON.Object([
            ("mediaId", JSON(film?.id)), ("mediaTitle", JSON(film?.title)), ("episode", film?.episode?.json ?? .null), ("posterUrl", JSON(film?.poster)),
            ("positionSeconds", JSON(position)), ("playing", JSON(playing)), ("updatedAt", JSON(updatedAt.rounded())),
            ("updatedBy", .string(updatedBy)), ("hostClientId", .null),
        ])
        if let speed { o["speed"] = JSON(speed) }
        if let source { o["source"] = source.json }
        if guestPick { o["guestPick"] = true }
        if let buffering { o["buffering"] = JSON(buffering) }
        if let sampledAt { o["sampledAt"] = JSON(sampledAt.rounded()) }
        if let playAt { o["playAt"] = JSON(playAt.rounded()) }
        if waitOnDrop { o["waitOnDrop"] = true }
        if hostOnly { o["hostOnly"] = true }
        if let cause { o["cause"] = ["by": .string(cause.by), "action": .string(cause.action.rawValue), "id": JSON(cause.id)] }
        return .object(o)
    }
}

/// What a guest asks of the host.
public enum RoomCommand: Hashable, Sendable {
    case play, pause
    case seek(Double, seq: Double?, at: Double?)

    init?(_ v: JSON?) {
        switch v?["action"]?.string {
        case "play": self = .play
        case "pause": self = .pause
        case "seek":
            guard let to = v?["positionSeconds"]?.double else { return nil }
            self = .seek(to, seq: v?["seq"]?.double, at: v?["at"]?.double)
        default: return nil
        }
    }

    var json: JSON {
        switch self {
        case .play: return ["action": "play"]
        case .pause: return ["action": "pause"]
        case .seek(let to, let seq, let at):
            var o = JSON.Object([("action", "seek"), ("positionSeconds", JSON(to))])
            if let seq { o["seq"] = JSON(seq) }
            if let at { o["at"] = JSON(at) }
            return .object(o)
        }
    }
}

/// "Come and watch this": sent when the host opens something.
public struct RoomInvite: Hashable, Sendable {
    public var film: RoomFilm
    public var movie: Bool
    public var background: String?
    public var logo: String?
    public var releaseInfo: String?
    public var proto: Int?
    /// Guests choose their own source.
    public var guestPick: Bool

    public init(film: RoomFilm, movie: Bool, background: String? = nil, logo: String? = nil, releaseInfo: String? = nil, proto: Int? = RoomProtocol.version, guestPick: Bool = false) {
        self.film = film; self.movie = movie; self.background = background; self.logo = logo
        self.releaseInfo = releaseInfo; self.proto = proto; self.guestPick = guestPick
    }

    init?(_ v: JSON?) {
        guard let o = v?.object, let id = o["mediaId"]?.string, !id.isEmpty else { return nil }
        self.init(film: RoomFilm(id: id, title: o["mediaTitle"]?.string, episode: RoomEpisode(o["episode"]), poster: o["posterUrl"]?.string),
                  movie: o["mediaType"]?.string != "series", background: o["backgroundUrl"]?.string, logo: o["logoUrl"]?.string,
                  releaseInfo: o["releaseInfo"]?.string, proto: o["proto"]?.int, guestPick: o["guestPick"]?.bool ?? false)
    }

    var json: JSON {
        var o = JSON.Object([("mediaId", .string(film.id)), ("mediaType", movie ? "movie" : "series"), ("mediaTitle", .string(film.title ?? ""))])
        if let releaseInfo { o["releaseInfo"] = .string(releaseInfo) }
        if let p = film.poster { o["posterUrl"] = .string(p) }
        if let background { o["backgroundUrl"] = .string(background) }
        if let logo { o["logoUrl"] = .string(logo) }
        if let e = film.episode { o["episode"] = e.json }
        if let proto { o["proto"] = JSON(proto) }
        if guestPick { o["guestPick"] = true }
        return .object(o)
    }
}

/// Which screen a person is on, in the words the others show. Only what the app needs of it is read.
public struct RoomPlace: Hashable, Sendable {
    public var kind: String
    public var film: RoomFilm?
    public var movie: Bool
    /// Which streaming service, addon or person the page is about.
    public var about: String?

    public init(kind: String, film: RoomFilm? = nil, movie: Bool = true, about: String? = nil) { self.kind = kind; self.film = film; self.movie = movie; self.about = about }

    /// What a page is about, by its kind.
    private static let subjects = ["service": "service", "addon-detail": "addonId", "person": "personId"]

    init?(_ v: JSON?) {
        guard let kind = v?["kind"]?.string else { return nil }
        let m = v?["meta"]
        self.init(kind: kind, film: m?["id"]?.string.map { RoomFilm(id: $0, title: m?["name"]?.string, episode: RoomEpisode(v?["episode"]), poster: m?["poster"]?.string) },
                  movie: m?["type"]?.string != "series", about: Self.subjects[kind].flatMap { v?[$0]?.text })
    }

    var json: JSON {
        var o = JSON.Object([("kind", .string(kind))])
        // A person goes by TMDB's number.
        if let field = Self.subjects[kind], let about { o[field] = kind == "person" ? Int(about).map { JSON($0) } ?? .string(about) : .string(about) }
        if let film {
            var m = JSON.Object([("id", .string(film.id)), ("type", movie ? "movie" : "series"), ("name", .string(film.title ?? ""))])
            if let p = film.poster { m["poster"] = .string(p) }
            o["meta"] = .object(m)
            if let e = film.episode, kind != "meta" { o["episode"] = e.json }
        }
        return .object(o)
    }
}

/// "Come here": a title or a page someone wants the others on.
public struct RoomSummons: Hashable, Sendable {
    public var film: RoomFilm?
    public var movie: Bool
    public var background: String?
    public var view: String?
    public var addon: String?
    public var label: String?
    public var year: String?

    public init(film: RoomFilm, movie: Bool, background: String?, year: String?) {
        self.film = film; self.movie = movie; self.background = background; self.year = year
    }

    /// To a page: "home", "discover", "anime", "queue" or "addons".
    public init(view: String, label: String) { movie = true; self.view = view; self.label = label }
    public init(addon: String, label: String) { movie = true; self.addon = addon; self.label = label }

    init?(_ v: JSON?) {
        guard let o = v?.object else { return nil }
        year = o["releaseInfo"]?.string
        film = o["mediaId"]?.string.map { RoomFilm(id: $0, title: o["mediaTitle"]?.string, poster: o["posterUrl"]?.string) }
        movie = o["mediaType"]?.string != "series"
        background = o["backgroundUrl"]?.string
        view = o["view"]?.string
        addon = o["addonId"]?.string
        label = o["label"]?.string
    }

    /// As the released app sends it to bring the others to a title (SummonTarget).
    var json: JSON {
        var o = JSON.Object()
        if let film {
            o["mediaId"] = .string(film.id)
            o["mediaType"] = .string(movie ? "movie" : "series")
            for (key, v) in [("mediaTitle", film.title), ("posterUrl", film.poster), ("backgroundUrl", background), ("releaseInfo", year)] { if let v { o[key] = .string(v) } }
        }
        for (key, v) in [("view", view), ("addonId", addon), ("label", label)] { if let v { o[key] = .string(v) } }
        return .object(o)
    }
}
