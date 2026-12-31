import Foundation

// The small rules around a watch party: which source is the host's, invite links, the room kept
// for a restart, and how the chat over the film reads (source-match.ts, source-descriptor.ts,
// invite.ts, rejoin.ts, chat-overlay-messages.ts, colors.ts, reactions.ts).

extension RoomSource {
    /// What the room may know of a source: its release, quality, size and torrent, not where it is.
    public init?(_ p: ParsedStream?, name: String? = nil, duration: Double? = nil) {
        self.init()
        let title = (p.map { $0.parsedTitle.nilIfBlank ?? $0.stream.title ?? "" } ?? name ?? "").trimmed
        if !title.isEmpty { self.title = title.take(200) }
        if let p {
            resolution = Self.tidy(p.resolution.rawValue)
            if let size = p.size, size.isFinite, size > 0 { sizeBytes = size.rounded() }
            if let hash = p.stream.infoHash?.trimmed.lowercased(), (16...64).contains(hash.count), hash.allSatisfy(\.isHexDigit) {
                infoHash = hash
                fileIdx = p.stream.fileIdx.flatMap { $0 >= 0 ? Int(exactly: $0) : nil }
            }
        }
        if let duration, duration.isFinite, duration > 0 { durationSec = (duration * 10).rounded() / 10 }
        if self == RoomSource() { return nil }
    }

    static func tidy(_ r: String?) -> String? {
        guard let r = r?.trimmed.lowercased(), !r.isEmpty else { return nil }
        return ["4k", "2160p", "uhd"].contains(r) ? "2160p" : r.take(16)
    }

    private static func words(_ s: String) -> Set<String> {
        Set(s.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }.map(String.init))
    }

    /// How surely `p` is this source: 1000 and more the same torrent, 300 and more a close one.
    public func match(_ p: ParsedStream) -> Double {
        var score = 0.0
        if let infoHash, p.stream.infoHash?.lowercased() == infoHash {
            score += 1000
            if let fileIdx, p.stream.fileIdx == Double(fileIdx) { score += 50 }
        }
        if let mine = Self.tidy(resolution), mine == Self.tidy(p.resolution.rawValue) { score += 200 }
        if let size = sizeBytes, size > 0, let theirs = p.size, theirs > 0 {
            score += 150 * max(0, 1 - abs(theirs - size) / (size * 0.35))
        }
        if let title {
            let mine = Self.words(title), theirs = Self.words(p.parsedTitle.nilIfBlank ?? p.stream.title ?? "")
            if !mine.isEmpty, !theirs.isEmpty {
                let shared = Double(mine.intersection(theirs).count)
                score += 120 * shared / (Double(mine.count + theirs.count) - shared)
            }
            let group = (p.releaseGroupNormalized ?? p.releaseGroup ?? "").lowercased().filter { $0.isASCII && ($0.isLetter || $0.isNumber) }
            if !group.isEmpty, mine.contains(group) { score += 40 }
        }
        return score
    }

    public enum Closeness: Sendable { case same, close }

    public func closeness(_ p: ParsedStream) -> Closeness? {
        let score = match(p)
        return score >= 1000 ? .same : score >= 300 ? .close : nil
    }

    /// The likeliest first, the rest in the order they had.
    public func nearest(_ list: [ScoredStream]) -> [ScoredStream] {
        list.map { ($0, match($0.parsed)) }.enumerated().sorted { ($0.element.1, $1.offset) > ($1.element.1, $0.offset) }.map(\.element.0)
    }

    /// The host's own torrent as a source, for a viewer whose addons don't list it.
    public var stream: AddonStream? {
        guard let infoHash, infoHash.count == 40 else { return nil }
        var s = AddonStream(addonId: "watch-together-host", addonName: "Host")
        s.name = "Watch Together"
        s.title = [title, resolution].compactMap { $0 }.joined(separator: " ").nilIfBlank ?? "Host stream"
        s.infoHash = infoHash
        s.fileIdx = fileIdx.map(Double.init)
        return s
    }
}

/// A link that puts someone in the room, on the relay it is at.
public struct RoomLink: Hashable, Sendable {
    public var relay: String
    public var room: String
    public init(relay: String, room: String) { self.relay = relay; self.room = room }

    private static let relayName = "harbor-relay", roomName = "harbor-room"

    /// Any address that carries the two: the app's own `harbor://together`, a web page's, or only the question part.
    public init?(_ text: String) {
        let text = text.trimmed
        let whole = text.contains(#/^[A-Za-z][A-Za-z0-9+.\-]*:\/\//#) ? text : "harbor://together" + (text.hasPrefix("?") ? text : "?" + text)
        guard let parts = URLComponents(string: whole), let scheme = parts.scheme?.lowercased() else { return nil }
        if scheme == "harbor" || scheme == "loaf" {
            guard parts.host == "together", parts.path.isEmpty || parts.path == "/", parts.user == nil, parts.port == nil, parts.fragment == nil else { return nil }
        } else if scheme != "http" && scheme != "https" { return nil }
        func only(_ name: String) -> String? {
            let all = (parts.queryItems ?? []).filter { $0.name == name }
            return all.count == 1 ? all[0].value?.trimmed.nilIfBlank : nil
        }
        guard let relay = only(Self.relayName), let room = only(Self.roomName)?.uppercased(), room.count == RoomCode.length,
              room.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }),
              let r = URLComponents(string: relay), ["ws", "wss"].contains(r.scheme?.lowercased() ?? ""), r.host?.isEmpty == false,
              r.user == nil, r.password == nil, r.fragment == nil else { return nil }
        self.init(relay: relay, room: room)
    }

    public var url: String {
        var parts = URLComponents()
        parts.scheme = "harbor"
        parts.host = "together"
        parts.queryItems = [URLQueryItem(name: Self.relayName, value: relay), URLQueryItem(name: Self.roomName, value: room.uppercased())]
        return parts.string ?? ""
    }
}

/// The room this app was in, kept so that a restart can offer to go back.
public struct SavedRoom: Hashable, Sendable {
    /// Whose party it was: another profile on this Mac never sees it.
    public var profile: String
    public var relay: String
    public var room: String
    public var at: Double
    public var film: RoomFilm?

    public init(profile: String, relay: String, room: String, at: Double, film: RoomFilm?) {
        self.profile = profile; self.relay = relay; self.room = room; self.at = at; self.film = film
    }

    private static let key = "harbor.together.lastRoom"
    /// A restart later than this starts fresh.
    static let window = 15.0 * 60_000

    public func keep(_ store: Store) {
        var o = JSON.Object([("profileId", .string(profile)), ("relayUrl", .string(relay)), ("room", .string(room)), ("at", JSON(at.rounded()))])
        if let film {
            o["film"] = ["id": .string(film.id), "title": JSON(film.title), "poster": JSON(film.poster), "episode": film.episode?.json ?? .null]
        }
        store.set(JSON.object(o).serialized, for: Self.key)
    }

    public static func forget(_ store: Store) { store.remove(key) }

    /// The room `profile` was in the last time, when that is recent and on the same relay.
    public static func recent(_ store: Store, profile: String, relay: String, now: Double) -> SavedRoom? {
        guard let o = store.string(key).flatMap({ try? JSON(parsing: $0) }), let room = o["room"]?.string, let at = o["at"]?.double else { return nil }
        guard now - at <= window else { forget(store); return nil }
        guard o["profileId"]?.string == profile, o["relayUrl"]?.string == relay else { return nil }
        let film = o["film"]?["id"]?.string.map { RoomFilm(id: $0, title: o["film"]?["title"]?.string, episode: RoomEpisode(o["film"]?["episode"]), poster: o["film"]?["poster"]?.string) }
        return SavedRoom(profile: profile, relay: relay, room: room, at: at, film: film)
    }
}

public struct RoomMessage: Hashable, Sendable, Identifiable {
    public var from: String
    public var name: String
    public var text: String
    public var at: Double
    public init(from: String, name: String, text: String, at: Double) { self.from = from; self.name = name; self.text = text; self.at = at }
    public var id: String { "\(from)-\(at)" }

    /// Over the film only what was just said, unless the viewer keeps the history open.
    public static func overFilm(_ all: [RoomMessage], now: Double, history: Bool) -> [RoomMessage] {
        history ? Array(all.suffix(50)) : Array(all.filter { now - $0.at < 7000 }.suffix(6))
    }

    /// Said by the same person soon after: its name isn't written again.
    public static func follows(_ m: RoomMessage, _ before: RoomMessage?) -> Bool {
        before.map { $0.from == m.from && m.at - $0.at < 90_000 } ?? false
    }
}

/// As many reactions as the relay passes on, so nobody sees one of their own that no one else got.
public struct ReactionLimit: Sendable {
    private var sent: [Double] = []
    public init() {}
    public mutating func take(_ now: Double) -> Bool {
        sent = sent.filter { now - $0 < 2000 }
        guard sent.count < 5 else { return false }
        sent.append(now)
        return true
    }
}

public enum RoomLook {
    /// The hue a name has when its owner chose no colour, the same in every Loaf.
    public static func hue(_ name: String) -> Int { name.unicodeScalars.reduce(0) { ($0 * 31 + Int($1.value > 0xffff ? 0xd800 + (($1.value - 0x10000) >> 10) : $1.value)) % 360 } }
}

/// What the host's room does when someone's connection drops.
public enum DropPolicy: String, CaseIterable, Sendable {
    case keepPlaying = "keep-playing", auto, always

    /// Whether to hold for someone who dropped. "Automatic" waits only in small rooms.
    func waits(people: Int, relay: Int?) -> Bool {
        guard (relay ?? 0) >= RoomProtocol.statusRelay else { return false }
        return self == .always || (self == .auto && people <= 3)
    }
}

/// The profile's choices about watch parties, by the released app's names.
public struct RoomSettings: Hashable, Sendable {
    public var relay: String
    public var guestsPick: Bool
    public var autoStart: Bool
    public var hostOnly: Bool
    public var drop: DropPolicy
    public var historyOpen: Bool
    /// The others see this pointer, and this viewer theirs.
    public var pointers: Bool

    public init(settings s: JSON.Object?) {
        relay = Self.current(s?["togetherRelayUrl"]?.string?.trimmed ?? "")
        guestsPick = s?["togetherGuestsPick"]?.bool ?? false
        autoStart = s?["togetherAutoStart"]?.bool ?? false
        hostOnly = s?["togetherHostOnlyControls"]?.bool ?? false
        drop = s?["togetherDropPolicy"]?.string.flatMap(DropPolicy.init(rawValue:)) ?? .keepPlaying
        historyOpen = s?["togetherChatHistoryOpen"]?.bool ?? false
        pointers = s?["togetherShareCursors"]?.bool ?? true
    }

    public static let publicRelay = "wss://harbor-relay.foreverwillin1.workers.dev"

    /// The public relay moved; addresses it had before lead to where it is now.
    static func current(_ relay: String) -> String {
        let bare = relay.lowercased().replacing(#/^(wss?|https?):\/\//#, with: "").replacing(#/\/$/#, with: "")
        return ["pub.harborcommunity.site", "pub.harbor.site"].contains(bare) ? publicRelay : relay
    }

    /// Whether a relay of one's own is too old for this app.
    public static func outdated(relay: String, version: Int?) -> Bool {
        URLComponents(string: relay)?.host != URLComponents(string: publicRelay)?.host && (version ?? 0) < RoomProtocol.neededRelay
    }
}
