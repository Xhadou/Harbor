import Foundation

/// Where a subtitle may come from (subtitles/provider-url.ts, provider-auth.ts). Providers and add-ons
/// answer with addresses of their choosing, so one that points into the viewer's own network is
/// dropped, unless it is the very add-on the viewer runs there.
public enum SubtitleAddress {
    static func ipv4(_ host: String) -> [Int]? {
        let p = host.split(separator: ".", omittingEmptySubsequences: false)
        guard p.count == 4, p.allSatisfy({ (1...3).contains($0.utf8.count) && $0.utf8.allSatisfy { $0 >= 0x30 && $0 <= 0x39 } }) else { return nil }
        let o = p.compactMap { Int($0) }
        return o.allSatisfy { $0 <= 255 } ? o : nil
    }

    private static func isPublic(v4 o: [Int]) -> Bool {
        let (a, b, c) = (o[0], o[1], o[2])
        switch a {
        case 0, 10, 127, 224...: return false
        case 100: return !(64...127).contains(b)
        case 169: return b != 254
        case 172: return !(16...31).contains(b)
        case 192: return !(b == 168 || b == 0 || (b == 88 && c == 99))
        case 198: return !(b == 18 || b == 19 || (b == 51 && c == 100))
        case 203: return !(b == 0 && c == 113)
        default: return true
        }
    }

    static func ipv6(_ host: String) -> [Int]? {
        let v = bare(host)
        guard v.contains(":") else { return nil }
        var a = in6_addr()
        guard inet_pton(AF_INET6, v, &a) == 1 else { return nil }
        return withUnsafeBytes(of: &a) { b in (0..<8).map { Int(b[$0 * 2]) << 8 | Int(b[$0 * 2 + 1]) } }
    }

    private static func isPublic(v6 s: [Int]) -> Bool {
        if s[..<5].allSatisfy({ $0 == 0 }), s[5] == 0xFFFF { return isPublic(v4: [s[6] >> 8, s[6] & 0xFF, s[7] >> 8, s[7] & 0xFF]) }
        guard s[0] & 0xE000 == 0x2000, s[0] != 0x2002 else { return false }
        return !(s[0] == 0x2001 && (s[1] == 0x0DB8 || s[1] < 0x0200))
    }

    static func bare(_ host: String) -> String {
        var h = host.lowercased()
        if h.hasPrefix("[") { h.removeFirst() }
        if h.hasSuffix("]") { h.removeLast() }
        return h
    }

    static func isPublic(host raw: String) -> Bool {
        var h = bare(raw)
        if h.hasSuffix(".") { h.removeLast() }
        if h.isEmpty || h == "localhost" { return false }
        if [".localhost", ".local", ".lan", ".internal", ".home.arpa"].contains(where: h.hasSuffix) { return false }
        if let o = ipv4(h) { return isPublic(v4: o) }
        if let s = ipv6(h) { return isPublic(v6: s) }
        return true
    }

    private static func parts(_ raw: String) -> URLComponents? {
        guard let u = URLComponents(string: raw), ["http", "https"].contains(u.scheme?.lowercased()), u.user == nil, u.password == nil,
              u.host?.isEmpty == false else { return nil }
        return u
    }

    public static func isSafe(_ raw: String) -> Bool { parts(raw).map { isPublic(host: $0.host!) } ?? false }

    private static func isLocal(_ host: String) -> Bool {
        let h = bare(host)
        if h == "localhost" || h.hasSuffix(".localhost") { return true }
        if let o = ipv4(h) {
            return o[0] == 0 || o[0] == 127 || o[0] == 10 || (o[0] == 169 && o[1] == 254) || (o[0] == 172 && (16...31).contains(o[1])) || (o[0] == 192 && o[1] == 168)
        }
        if let s = ipv6(h) { return isLoopback(h) || s[0] & 0xFFC0 == 0xFE80 || s[0] & 0xFE00 == 0xFC00 }
        return false
    }

    private static func isLoopback(_ host: String) -> Bool {
        let h = bare(host)
        if h == "localhost" || h.hasSuffix(".localhost") { return true }
        if let o = ipv4(h) { return o[0] == 127 }
        guard let s = ipv6(h) else { return false }
        return (s[..<7].allSatisfy { $0 == 0 } && s[7] <= 1) || (s[..<5].allSatisfy { $0 == 0 } && s[5] == 0xFFFF && s[6] >> 8 == 127)
    }

    /// Served by the same origin as the add-on the viewer installed from their own network. The names
    /// of this Mac (localhost, 127.x, ::1) count as one.
    public static func isLocalAddon(_ raw: String, addon: String) -> Bool {
        guard let u = parts(raw), let b = URLComponents(string: addon), ["http", "https"].contains(b.scheme?.lowercased()),
              let host = b.host, isLocal(host) else { return false }
        func port(_ c: URLComponents) -> Int { c.port ?? (c.scheme?.lowercased() == "https" ? 443 : 80) }
        guard u.scheme?.lowercased() == b.scheme?.lowercased(), port(u) == port(b) else { return false }
        return (isLoopback(u.host!) && isLoopback(host)) || bare(u.host!) == bare(host)
    }

    /// The one origin a provider's key is ever sent to.
    static func isExactly(_ host: String, _ raw: String) -> Bool {
        guard let u = parts(raw), u.scheme?.lowercased() == "https", u.host?.lowercased() == host else { return false }
        return u.port == nil || u.port == 443
    }
}

/// The viewer's own keys for the providers that need one (Settings › Subtitles › Sources).
public struct SubtitleKeys: Sendable, Equatable {
    public var subdl: String?
    public var subsource: String?
    public var openSubtitles: String?

    public init(subdl: String? = nil, subsource: String? = nil, openSubtitles: String? = nil) {
        func clean(_ s: String?) -> String? { s.map(JS.trim).flatMap { $0.isEmpty ? nil : $0 } }
        self.subdl = clean(subdl); self.subsource = clean(subsource); self.openSubtitles = clean(openSubtitles)
    }

    public static let subsourceHost = "api.subsource.net"
    public static let subdlHost = "api.subdl.com"

    /// The request with its provider's key, which never goes to any other address.
    func signed(_ url: String, headers: [String: String]) -> HTTPRequest {
        var h = headers, u = url
        if let subsource, SubtitleAddress.isExactly(Self.subsourceHost, url) { h["X-API-Key"] = subsource }
        if let subdl, SubtitleAddress.isExactly(Self.subdlHost, url), var c = URLComponents(string: url),
           c.queryItems?.contains(where: { $0.name.lowercased() == "api_key" }) != true {
            c.percentEncodedQuery = [c.percentEncodedQuery, formEncoded([("api_key", subdl)])].compactMap { $0 }.joined(separator: "&")
            u = c.string ?? url
        }
        return HTTPRequest("GET", u, headers: h)
    }
}
