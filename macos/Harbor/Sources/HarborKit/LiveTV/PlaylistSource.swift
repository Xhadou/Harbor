import CryptoKit
import Foundation

public struct XtreamCreds: Sendable, Hashable {
    /// `scheme://host[:port]`, without a path.
    public var base: String
    public var username: String
    public var password: String

    public init(base: String, username: String, password: String) { self.base = base; self.username = username; self.password = password }

    /// From what somebody typed; nil when something is missing or it is no web address.
    public init?(server: String, username: String, password: String) {
        let u = JS.trim(username), p = JS.trim(password)
        guard LiveAddress.isWeb(JS.trim(server)), !u.isEmpty, !p.isEmpty, let url = WebURL(Self.withoutSlashes(JS.trim(server))) else { return nil }
        self.init(base: url.origin, username: u, password: p)
    }

    /// From a `get.php` or `player_api.php` address.
    public init?(url: String) {
        guard let u = WebURL(url), let name = u.parameter("username").given, let password = u.parameter("password").given,
              u.path.lowercased().hasSuffix("get.php") || u.path.lowercased().hasSuffix("player_api.php") else { return nil }
        self.init(base: u.origin, username: name, password: password)
    }

    static func withoutSlashes(_ s: String) -> String {
        var s = s
        while s.hasSuffix("/") { s.removeLast() }
        return s
    }
}

/// A playlist as it was added (playlists-store.ts, playlist-entry.ts). The list travels in the profile's
/// vault as the released apps write it, so fields this app doesn't know stay as they came.
public struct PlaylistSource: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable { case m3u, xtream, epg }

    /// The entry as stored.
    public private(set) var raw: JSON.Object
    /// Added from a file on this Mac: its text is kept here and the entry stays off the other devices, which couldn't open it.
    public var isLocal = false

    public init?(_ json: JSON) {
        guard let o = json.object, let id = o["id"]?.string, !id.isEmpty else { return nil }
        raw = o
        isLocal = o["local"]?.bool == true
    }

    public var id: String { raw["id"]?.string ?? "" }
    public var name: String { raw["name"]?.string ?? "" }
    public var url: String { raw["url"]?.string ?? "" }
    public var epgUrl: String? { raw["epgUrl"]?.string.given }
    public var kind: Kind { raw["kind"]?.string.flatMap(Kind.init) ?? .m3u }
    public var headerChecked: Bool { raw["epgHeaderChecked"]?.bool == true }

    public var xtream: (server: String, username: String, password: String)? {
        guard let x = raw["xtream"]?.object else { return nil }
        return (x["server"]?.string ?? "", x["username"]?.string ?? "", x["password"]?.string ?? "")
    }

    /// The Xtream sign-in, from its own fields or a `get.php` address.
    public var creds: XtreamCreds? {
        xtream.flatMap { XtreamCreds(server: $0.server, username: $0.username, password: $0.password) } ?? XtreamCreds(url: url)
    }

    /// Where its guide is: what was set, else what the address says.
    public var guideUrls: [String] { epgUrl.map { [$0] } ?? M3U.derivedGuideUrls(url) }

    /// With the guide its first line named. The mark keeps one that names none from being fetched just to look again.
    public func discovered(epgUrl found: String?) -> PlaylistSource {
        guard kind == .m3u, !(headerChecked && (epgUrl != nil || found == nil)) else { return self }
        var out = self
        if epgUrl == nil, let found { out.raw["epgUrl"] = .string(found) }
        out.raw["epgHeaderChecked"] = true
        return out
    }

    /// Changes when anything it is loaded from does. Held as a hash: the parts are secrets.
    var signature: String {
        let x = xtream
        let text = JSON.array([.string(kind.rawValue), .string(url), .string(epgUrl ?? ""), .string(x?.server ?? ""), .string(x?.username ?? ""), .string(x?.password ?? "")]).serialized
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    public static func newId(now: Int = nowMs(), random: Int = .random(in: 0..<1000)) -> String { "pl-\(now)-\(random)" }
}

/// What the form for a playlist holds, and the entry it becomes.
public struct PlaylistForm: Sendable, Hashable {
    public var name = ""
    public var kind = PlaylistSource.Kind.m3u
    public var url = ""
    public var epgUrl = ""
    public var server = ""
    public var username = ""
    public var password = ""

    public init() {}
    public init(_ s: PlaylistSource) {
        name = s.name; kind = s.kind; url = s.url; epgUrl = s.epgUrl ?? ""
        if let x = s.xtream { server = x.server; username = x.username; password = x.password }
        // The one its server has isn't shown: there is nothing to fill in then.
        if kind == .xtream, epgUrl == serverGuide { epgUrl = "" }
    }

    private var serverGuide: String { "\(XtreamCreds.withoutSlashes(server))/xmltv.php?username=\(JS.encodeURIComponent(username))&password=\(JS.encodeURIComponent(password))" }

    public func entry(id: String, replacing old: PlaylistSource? = nil) -> PlaylistSource {
        var o = old?.raw ?? JSON.Object()
        for k in ["url", "epgUrl", "xtream", "epgHeaderChecked"] { o[k] = nil }
        o["id"] = .string(id)
        o["name"] = .string(name)
        o["kind"] = .string(kind.rawValue)
        switch kind {
        case .xtream:
            let base = XtreamCreds.withoutSlashes(server), u = JS.encodeURIComponent(username), p = JS.encodeURIComponent(password)
            o["url"] = .string("\(base)/get.php?username=\(u)&password=\(p)&type=m3u_plus&output=ts")
            o["epgUrl"] = .string(epgUrl.isEmpty ? serverGuide : epgUrl)
            o["xtream"] = ["server": .string(base), "username": .string(username), "password": .string(password)]
        case .epg:
            o["url"] = ""
            o["epgUrl"] = .string(epgUrl)
        case .m3u:
            o["url"] = .string(url)
            if !epgUrl.isEmpty { o["epgUrl"] = .string(epgUrl) }
        }
        return PlaylistSource(.object(o))!
    }

    /// An entry whose text came from a file on this Mac.
    public static func file(id: String, name: String) -> PlaylistSource {
        PlaylistSource(["id": .string(id), "name": .string(name), "url": "", "kind": "m3u", "local": true])!
    }
}

/// What kind of server an address is (ingest/detect.ts).
public enum ProviderShape: Sendable, Equatable {
    case xtream(XtreamCreds)
    /// `middleware`: an address that may only lead to the playlist.
    case m3u(url: String, middleware: Bool)
    case guide(url: String)
    case invalid(String)

    private static let middlewarePath = JSRegex(#"\/(iptv|m3u|playlist|xmltv|threadfin|xteve)\b"#, "i")
    private static let playlistFile = JSRegex(#"\.m3u8?(\?|$)"#, "i")

    public init(_ s: PlaylistSource) {
        if s.kind == .epg {
            let url = JS.trim(s.epgUrl ?? s.url)
            self = url.isEmpty ? .invalid("EPG source has no URL.") : .guide(url: url)
            return
        }
        if let c = s.creds { self = .xtream(c); return }
        if s.kind == .xtream {
            self = .invalid("Xtream credentials are incomplete. Check the server URL, username, and password.")
            return
        }
        let url = JS.trim(s.url)
        if url.isEmpty { self = .invalid("Playlist source has no URL."); return }
        guard LiveAddress.isWeb(url) else {
            self = .invalid("That does not look like a playlist URL. Use an http(s) M3U link or Xtream server.")
            return
        }
        var middleware = false
        if let u = WebURL(url), !Self.playlistFile.test(u.path) {
            middleware = Self.middlewarePath.test(u.path) || (u.path == "/" && !u.hasQuery)
        }
        self = .m3u(url: url, middleware: middleware)
    }
}
