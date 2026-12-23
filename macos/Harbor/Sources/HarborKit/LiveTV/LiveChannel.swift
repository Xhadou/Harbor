import Foundation

/// One line of a playlist (src/lib/iptv/types.ts). Its address can hold a sign-in: it is never logged.
public struct LiveChannel: Sendable, Hashable, Identifiable {
    public var id: String
    public var tvgId: String?
    public var name: String
    public var logo: String?
    public var group: String?
    public var url: String
    public var catchupSource: String?
    public var durationSec: Double?
    public var attrs: ChannelAttrs

    public init(id: String, tvgId: String? = nil, name: String, logo: String? = nil, group: String? = nil, url: String,
                catchupSource: String? = nil, durationSec: Double? = nil, attrs: ChannelAttrs = ChannelAttrs()) {
        self.id = id; self.tvgId = tvgId; self.name = name; self.logo = logo; self.group = group; self.url = url
        self.catchupSource = catchupSource; self.durationSec = durationSec; self.attrs = attrs
    }

    public static let uncategorized = "Uncategorized"
    public var groupName: String { group ?? Self.uncategorized }

    /// The playlist it is from: the first part of its id.
    public var sourceId: String { Self.sourceId(of: id) }
    static func sourceId(of id: String) -> String {
        id.range(of: "::").map { String(id[..<$0.lowerBound]) } ?? id
    }

    public var number: String? {
        for k in ["tvg-chno", "channel-number", "chno"] { if let v = attrs[k], !v.isEmpty { return v } }
        return nil
    }

    /// Its picture, when it is one from the web: a playlist can come from anyone.
    public var art: String? { logo.flatMap { LiveAddress.isWeb($0) ? $0 : nil } }

    /// What the playlist wants sent along (channel-headers.ts).
    public var headers: [String: String] {
        func first(_ keys: String...) -> String? { keys.lazy.compactMap { attrs[$0] }.first { !$0.isEmpty } }
        var out: [String: String] = [:]
        out["User-Agent"] = first("vlcopt-user-agent", "http-user-agent")
        out["Referer"] = first("vlcopt-referrer", "http-referrer")
        out["Cookie"] = first("vlcopt-cookie")
        return out
    }
}

/// A channel's attributes in the order the playlist gave them: a handful each, tens of thousands of times over.
public struct ChannelAttrs: Sendable, Hashable, ExpressibleByDictionaryLiteral {
    public struct Pair: Sendable, Hashable { public var key: String; public var value: String }
    public private(set) var pairs: [Pair] = []

    public init() {}
    public init(dictionaryLiteral elements: (String, String)...) { for (k, v) in elements { self[k] = v } }

    public subscript(key: String) -> String? {
        get { pairs.first { $0.key == key }?.value }
        set {
            if let i = pairs.firstIndex(where: { $0.key == key }) {
                if let newValue { pairs[i].value = newValue } else { pairs.remove(at: i) }
            } else if let newValue {
                pairs.append(Pair(key: key, value: newValue))
            }
        }
    }
    public var isEmpty: Bool { pairs.isEmpty }
}

public struct LivePlaylist: Sendable {
    public var id: String
    public var name: String
    public var url: String
    public var epgUrl: String?
    public var channels: [LiveChannel]
    public var groups: [String]
    public var fetchedAt: Int

    public init(id: String, name: String, url: String, epgUrl: String? = nil, channels: [LiveChannel], groups: [String], fetchedAt: Int) {
        self.id = id; self.name = name; self.url = url; self.epgUrl = epgUrl; self.channels = channels; self.groups = groups; self.fetchedAt = fetchedAt
    }

    /// Without the lines that only divide others (shapePlaylist).
    public init(_ source: PlaylistSource, channels: [LiveChannel], now: Int = nowMs()) {
        let kept = channels.filter { !Dividers.isDivider($0.name) }
        self.init(id: source.id, name: source.name, url: source.url, epgUrl: source.epgUrl, channels: kept,
                  groups: Array(Set(kept.compactMap(\.group).filter { !$0.isEmpty })).sorted(by: JS.localeBefore), fetchedAt: now)
    }
}

/// What a playlist may point at. It can come from anyone, so only the network: no file, no script, no filter graph.
public enum LiveAddress {
    static let streams: Set<String> = ["http", "https", "rtmp", "rtmps", "rtmpe", "rtmpt", "rtsp", "rtsps", "rtp", "udp", "mms", "mmsh", "mmst", "srt"]

    static func scheme(_ s: String) -> String? {
        guard let r = s.range(of: "://") else { return nil }
        let head = s[..<r.lowerBound]
        return head.utf8.allSatisfy { ($0 | 0x20 >= 0x61 && $0 | 0x20 <= 0x7A) } ? head.lowercased() : nil
    }

    public static func isWeb(_ s: String) -> Bool { ["http", "https"].contains(scheme(s) ?? "") }
    public static func isPlayable(_ s: String) -> Bool {
        streams.contains(scheme(s) ?? "") && !s.unicodeScalars.contains { $0.value < 0x20 }
    }
}

/// Lines that only divide others: "##### SPORTS #####" (divider-filter.ts).
enum Dividers {
    private static let patterns = [
        #"^[#=\-~*_+]{3,}\s*\S.*?\S\s*[#=\-~*_+]{3,}$"#, #"^[<>]{2,}.+?[<>]{2,}$"#, #"^[▶◀▸◂►◄]+.+?[▶◀▸◂►◄]+$"#,
        #"^[─━═]{3,}.+?[─━═]{3,}$"#, #"^\.{3,}.+?\.{3,}$"#, #"^[#=\-~*_+.]{4,}$"#,
    ].map { JSRegex($0) }
    private static let symbol = JSRegex(#"[^\p{L}\p{M}\p{N}\s]"#, "gu")

    static func isDivider(_ name: String) -> Bool {
        // Nearly every name starts with a letter or a digit, and then only the share of symbols counts.
        let u = JS.trim(Array(name.utf16))
        guard let first = u.first else { return true }
        let h = JSHaystack(units: u)
        let plain = (first >= 0x30 && first <= 0x39) || (first | 0x20 >= 0x61 && first | 0x20 <= 0x7A)
        if !plain, patterns.contains(where: { $0.test(h) }) { return true }
        if u.count < 5 { return false }
        let letters = u.reduce(0) { $0 + (($1 >= 0x30 && $1 <= 0x39) || ($1 | 0x20 >= 0x61 && $1 | 0x20 <= 0x7A) || $1 == 0x20 ? 1 : 0) }
        if Double(u.count - letters) / Double(u.count) <= 0.55 { return false }
        return Double(symbol.allMatches(h).count) / Double(u.count) > 0.55
    }
}

extension JS {
    /// `a.localeCompare(b) < 0`.
    static func localeBefore(_ a: String, _ b: String) -> Bool { localeCompare(a, b) == .orderedAscending }
    private static let english = Locale(identifier: "en_US")
    static func localeCompare(_ a: String, _ b: String) -> ComparisonResult { a.compare(b, options: [], range: nil, locale: english) }

    /// `encodeURIComponent`.
    static func encodeURIComponent(_ s: String) -> String {
        var out = [UInt8]()
        let hex = Array("0123456789ABCDEF".utf8)
        for b in s.utf8 {
            switch b {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2D, 0x5F, 0x2E, 0x21, 0x7E, 0x2A, 0x27, 0x28, 0x29: out.append(b)
            default: out += [0x25, hex[Int(b >> 4)], hex[Int(b & 15)]]
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// `decodeURIComponent`; nil where it would throw.
    static func decodeURIComponent(_ s: String) -> String? {
        s.utf8.contains(0x25) ? s.removingPercentEncoding : s
    }
}

/// An address read the way the browser's `URL` reads it, as far as playlists need it.
struct WebURL {
    var scheme: String
    /// The host and, unless it is the scheme's own, the port.
    var host: String
    var hostname: String
    var path: String
    var query: [(String, String)]
    var hasQuery: Bool
    private var parts: URLComponents

    init?(_ text: String, base: String? = nil) {
        let trimmed = JS.trimURL(text)
        guard let url = URL(string: trimmed, relativeTo: base.flatMap(URL.init(string:)))?.absoluteURL,
              var c = URLComponents(url: url, resolvingAgainstBaseURL: true), let s = c.scheme?.lowercased(), let h = c.percentEncodedHost, !h.isEmpty else { return nil }
        scheme = s; hostname = h.lowercased()
        c.scheme = s; c.percentEncodedHost = hostname
        if (s == "http" && c.port == 80) || (s == "https" && c.port == 443) { c.port = nil }
        if c.percentEncodedPath.isEmpty { c.percentEncodedPath = "/" }
        host = hostname + (c.port.map { ":\($0)" } ?? "")
        path = c.percentEncodedPath
        hasQuery = !(c.percentEncodedQuery ?? "").isEmpty
        query = (c.percentEncodedQuery ?? "").split(separator: "&").map { pair in
            let kv = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).map {
                let t = $0.replacingOccurrences(of: "+", with: " ")
                return t.removingPercentEncoding ?? t
            }
            return (kv[0], kv.count > 1 ? kv[1] : "")
        }
        parts = c
    }

    var origin: String { "\(scheme)://\(host)" }
    var text: String { parts.string ?? "" }
    func parameter(_ name: String) -> String? { query.first { $0.0 == name }?.1 }
}
