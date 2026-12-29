import Foundation

/// What a plugin may reach, and what it may say there (host-http.ts, blocklist.ts): the public web
/// alone. Names are checked here, the addresses they stand for in `FencedHTTP`.
public struct PluginFence: Sendable {
    public struct Refusal: Error, Equatable, Sendable, CustomStringConvertible {
        public let description: String
    }

    private let hosts: Set<String>, suffixes: [String]

    /// `blocked`: `{ hosts: [...], suffixes: [...] }`, the trackers nothing here asks.
    public init(blocked: JSON) {
        hosts = Set(blocked["hosts"]?.array?.compactMap(\.string) ?? [])
        suffixes = blocked["suffixes"]?.array?.compactMap(\.string) ?? []
    }

    /// The address written out in full; throws when it leads anywhere but the public web.
    public func allow(_ raw: String) throws -> URL {
        guard let url = Self.url(raw), let host = url.host()?.lowercased(), !host.isEmpty else { throw Refusal(description: "not an address") }
        guard url.scheme == "http" || url.scheme == "https" else { throw Refusal(description: "scheme not allowed: \(url.scheme ?? "")") }
        if Self.isPrivate(host) { throw Refusal(description: "blocked private host: \(host)") }
        if hosts.contains(host) || suffixes.contains(where: host.hasSuffix) { throw Refusal(description: "blocked tracker host: \(host)") }
        return url
    }

    /// As a browser reads one: the scheme and the host in lower case, 0x7f.1 as 127.0.0.1, a path at least.
    static func url(_ raw: String, from base: URL? = nil) -> URL? {
        guard let absolute = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: base)?.absoluteURL,
              var c = URLComponents(url: absolute, resolvingAgainstBaseURL: true), let scheme = c.scheme?.lowercased() else { return nil }
        c.scheme = scheme
        guard scheme == "http" || scheme == "https" else { return c.url }
        guard let host = c.host?.lowercased(), !host.isEmpty else { return nil }
        var v4 = in_addr()
        c.host = !host.contains(":") && inet_aton(host, &v4) != 0 ? NetAddress(v4).text : host
        if c.port == (scheme == "http" ? 80 : 443) { c.port = nil }
        if c.percentEncodedPath.isEmpty { c.percentEncodedPath = "/" }
        return c.url
    }

    static func isPrivate(_ host: String) -> Bool {
        let h = host.trimmingCharacters(in: ["[", "]"]).lowercased().trimmingSuffix(".")
        if h == "localhost" || [".localhost", ".local", ".internal"].contains(where: h.hasSuffix) { return true }
        return NetAddress(h).map { !$0.isPublic } ?? false
    }

    // MARK: Headers

    private static let never: Set<String> = ["host", "content-length", "connection", "transfer-encoding", "te", "upgrade", "keep-alive", "accept-encoding", "set-cookie"]
    private static let theirs: Set<String> = [
        "content-type", "content-length", "last-modified", "etag", "date", "cache-control", "expires", "content-language", "content-encoding", "content-disposition",
        "content-range", "accept-ranges", "retry-after", "link", "location", "vary", "age", "server",
    ]

    /// `open`: a plugin asking for sources may set these itself. While it is only being looked at,
    /// where it comes from and who is asking stay out of it.
    static func sent(_ headers: [String: String], open: Bool) -> [String: String] {
        headers.filter { name, _ in
            let n = name.lowercased()
            if never.contains(n) || n.hasPrefix("x-harbor") || n.hasPrefix("proxy-") { return false }
            return open || !(["cookie", "authorization", "origin", "referer"].contains(n) || n.hasPrefix("sec-"))
        }
    }

    static func shown(_ headers: [String: String]) -> [String: String] { headers.filter { theirs.contains($0.key.lowercased()) } }

    // MARK: One site

    private static let countryParts: Set<String> = [
        "ac", "co", "com", "org", "net", "gov", "edu", "ne", "or", "go", "gr", "ad", "ed", "lg", "nom", "mil", "sch", "gob", "gub", "web", "info", "biz", "ltd", "plc", "me",
    ]
    /// Hosts whose names belong to different people, one label below.
    private static let shared: Set<String> = [
        "github.io", "gitlab.io", "workers.dev", "pages.dev", "vercel.app", "netlify.app", "herokuapp.com", "web.app", "firebaseapp.com", "blogspot.com", "onrender.com",
        "fly.dev", "r2.dev", "glitch.me", "surge.sh", "ngrok.io", "ngrok-free.app", "trycloudflare.com", "deno.dev", "hf.space", "b-cdn.net", "azurewebsites.net", "appspot.com", "now.sh",
    ]
    private static let apart = ["amazonaws.com", "cloudfront.net", "localhost"]

    /// Without the whole list of public suffixes: where it can't be told, two hosts are two sites.
    static func sameSite(_ a: String?, _ b: String?) -> Bool {
        guard let a = a?.lowercased().trimmingSuffix("."), let b = b?.lowercased().trimmingSuffix("."), !a.isEmpty, !b.isEmpty else { return false }
        if a == b { return true }
        guard let site = site(a) else { return false }
        return site == self.site(b)
    }

    private static func site(_ host: String) -> String? {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count >= 2, NetAddress(host) == nil, !apart.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else { return nil }
        let two = labels.suffix(2).joined(separator: ".")
        let deep = shared.contains(two) || (labels.last!.count == 2 && countryParts.contains(String(labels[labels.count - 2])))
        guard deep else { return two }
        return labels.count >= 3 ? labels.suffix(3).joined(separator: ".") : nil
    }
}

/// An address on the network, v4 or v6.
struct NetAddress: Hashable, Sendable {
    let bytes: [UInt8]

    init(_ v4: in_addr) { bytes = withUnsafeBytes(of: v4) { Array($0) } }
    init(_ v6: in6_addr) { bytes = withUnsafeBytes(of: v6) { Array($0) } }

    init?(_ text: String) {
        var four = in_addr(), six = in6_addr()
        if inet_pton(AF_INET, text, &four) == 1 { self.init(four) } else if inet_pton(AF_INET6, text, &six) == 1 { self.init(six) } else { return nil }
    }

    var isV4: Bool { bytes.count == 4 }

    var text: String {
        var out = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
        _ = bytes.withUnsafeBytes { inet_ntop(isV4 ? AF_INET : AF_INET6, $0.baseAddress, &out, socklen_t(out.count)) }
        return String(decoding: out.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    /// http_fetch.rs `is_public_network_ip`: nothing at home, on this Mac, or set aside for special use.
    var isPublic: Bool {
        if !isV4 {
            if bytes.prefix(10).allSatisfy({ $0 == 0 }), bytes[10] == 0xff, bytes[11] == 0xff { return NetAddress(four: bytes.suffix(4)).isPublic }
            let a = UInt16(bytes[0]) << 8 | UInt16(bytes[1]), b = UInt16(bytes[2]) << 8 | UInt16(bytes[3])
            return a & 0xe000 == 0x2000 && a != 0x2002 && !(a == 0x2001 && (b == 0x0db8 || b < 0x0200))
        }
        return switch (bytes[0], bytes[1], bytes[2]) {
        case (0, _, _), (10, _, _), (127, _, _), (224..., _, _), (100, 64...127, _), (169, 254, _), (172, 16...31, _), (192, 168, _), (192, 0, _), (192, 88, 99),
             (198, 18...19, _), (198, 51, 100), (203, 0, 113): false
        default: true
        }
    }

    private init(four: ArraySlice<UInt8>) { bytes = Array(four) }
}

private extension String {
    func trimmingSuffix(_ s: String) -> String { hasSuffix(s) ? String(dropLast(s.count)) : self }
}
