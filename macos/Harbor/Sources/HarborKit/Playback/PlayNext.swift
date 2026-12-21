import Foundation

// A title the launcher's Play Next row (Android) or any other deep link asks to open, and the
// address that asks for it, in Android's `Uri` encoding so one written by either side is read by
// the other. Putting the row together is the platform's.

/// A title the launcher asked to open.
public struct TitleLink: Hashable, Sendable {
    public var type: String
    public var id: String
    public var name: String
    public var videoId: String?

    public init(type: String, id: String, name: String, videoId: String?) {
        self.type = type; self.id = id; self.name = name; self.videoId = videoId
    }
}

public enum PlayNext {
    public static let scheme = "harbor-tv"
    public static let maxPrograms = 10

    /// `harbor-tv://title/<type>/<id>?name=<name>[&video=<video>]`
    public static func link(_ item: LibItem) -> String {
        var out = "\(scheme)://title/\(encode(item.type))/\(encode(item.id))?name=\(encode(item.name))"
        if let video = item.state?.videoId, video != item.id { out += "&video=\(encode(video))" }
        return out
    }

    public static func parse(_ url: String?) -> TitleLink? {
        guard let url, let parts = Parts(url), parts.scheme == scheme, parts.host == "title" else { return nil }
        let segments = parts.pathSegments
        guard segments.count == 2 else { return nil }
        return TitleLink(type: segments[0], id: segments[1], name: parts.queryParameter("name") ?? "", videoId: parts.queryParameter("video"))
    }

    /// `Uri.encode`: letters, digits and `_-!.~'()*` stay, every other byte is %XX.
    static func encode(_ s: String) -> String {
        var out = ""
        for b in s.utf8 {
            if (b >= 0x41 && b <= 0x5A) || (b >= 0x61 && b <= 0x7A) || (b >= 0x30 && b <= 0x39) || "_-!.~'()*".utf8.contains(b) {
                out.unicodeScalars.append(Unicode.Scalar(b))
            } else {
                out += String(format: "%%%02X", b)
            }
        }
        return out
    }

    /// `Uri.decode` (or, for a query value, with `+` as a space): a broken escape is U+FFFD.
    static func decode(_ s: String, plusIsSpace: Bool) -> String {
        let b = Array(s.utf8)
        var bytes: [UInt8] = []
        var i = 0
        func hex(_ c: UInt8) -> UInt8? {
            switch c {
            case 0x30...0x39: c - 0x30
            case 0x41...0x46: c - 0x41 + 10
            case 0x61...0x66: c - 0x61 + 10
            default: nil
            }
        }
        while i < b.count {
            let c = b[i]
            i += 1
            if c == 0x2B {
                bytes.append(plusIsSpace ? 0x20 : 0x2B)
            } else if c == 0x25 {
                if i + 2 <= b.count, let h = hex(b[i]), let l = hex(b[i + 1]) {
                    bytes.append(h << 4 | l)
                    i += 2
                } else {
                    bytes += Array("\u{FFFD}".utf8)
                    return String(decoding: bytes, as: UTF8.self)
                }
            } else {
                bytes.append(c)
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// The parts of an address as `Uri.parse` finds them.
    private struct Parts {
        let scheme: String
        let host: String?
        let path: String
        let query: String?

        init?(_ s: String) {
            guard let colon = s.firstIndex(of: ":") else { return nil }
            scheme = String(s[..<colon])
            var rest = s[s.index(after: colon)...]
            if let hash = rest.firstIndex(of: "#") { rest = rest[..<hash] }
            guard rest.hasPrefix("//") else { return nil }
            rest = rest.dropFirst(2)
            let authorityEnd = rest.firstIndex(where: { $0 == "/" || $0 == "?" }) ?? rest.endIndex
            var authority = String(rest[..<authorityEnd])
            rest = rest[authorityEnd...]
            if let at = authority.lastIndex(of: "@") { authority = String(authority[authority.index(after: at)...]) }
            host = authority.isEmpty ? nil : String(authority.prefix { $0 != ":" })
            if let q = rest.firstIndex(of: "?") {
                path = String(rest[..<q])
                query = String(rest[rest.index(after: q)...])
            } else {
                path = String(rest)
                query = nil
            }
        }

        var pathSegments: [String] {
            path.split(separator: "/", omittingEmptySubsequences: true).map { PlayNext.decode(String($0), plusIsSpace: false) }
        }

        func queryParameter(_ key: String) -> String? {
            guard let query else { return nil }
            let encodedKey = PlayNext.encode(key)
            for pair in query.split(separator: "&", omittingEmptySubsequences: false) {
                let name = pair.prefix { $0 != "=" }
                guard name == encodedKey else { continue }
                if name.count == pair.count { return "" }
                return PlayNext.decode(String(pair.dropFirst(name.count + 1)), plusIsSpace: true)
            }
            return nil
        }
    }
}
