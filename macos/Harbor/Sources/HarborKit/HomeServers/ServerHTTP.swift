import Foundation

/// Where a server is, as typed (transport.ts).
public enum ServerAddress {
    /// `http://` where no scheme is given; nothing after the path, no sign-in in it. A path stays:
    /// a server can stand below one behind a proxy.
    public static func normalized(_ typed: String) -> String? {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var c = URLComponents(string: hasScheme(trimmed) ? trimmed : "http://\(trimmed)"),
              let scheme = c.scheme?.lowercased(), scheme == "http" || scheme == "https", let host = c.host, !host.isEmpty else { return nil }
        c.scheme = scheme
        c.host = host.lowercased()
        c.user = nil
        c.password = nil
        c.query = nil
        c.fragment = nil
        if c.port == (scheme == "http" ? 80 : 443) { c.port = nil }
        while c.path.hasSuffix("/") { c.path.removeLast() }
        return c.string
    }

    /// The addresses to try, in order: as typed, the provider's own port where none was, then the
    /// same with the other of http and https.
    public static func candidates(_ typed: String, _ provider: ServerProvider) -> [String] {
        var trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard !trimmed.isEmpty, let seed = URLComponents(string: hasScheme(trimmed) ? trimmed : "http://\(trimmed)") else { return [] }
        let first = seed.scheme?.lowercased() == "https" ? "https" : "http"
        var out: [String] = []
        for scheme in [first, first == "http" ? "https" : "http"] {
            var c = seed
            c.scheme = scheme
            var ways = [c]
            if c.port == nil { c.port = provider.defaultPort; ways.append(c) }
            for w in ways { if let s = w.string.flatMap(normalized), !out.contains(s) { out.append(s) } }
        }
        return out
    }

    private static func hasScheme(_ s: String) -> Bool { s.prefixMatch(of: /[a-zA-Z][a-zA-Z0-9+.\-]*:\/\//) != nil }

    /// `path` under a server's address; nil when it would lead anywhere else.
    static func url(_ origin: String, _ path: String) -> URL? {
        guard let base = URL(string: origin + "/"), let u = URL(string: hasScheme(path) ? path : "\(origin)/\(path.drop { $0 == "/" })") else { return nil }
        return sameOrigin(u, base) && u.user() == nil && u.password() == nil ? u : nil
    }

    static func sameOrigin(_ a: URL, _ b: URL) -> Bool {
        func port(_ u: URL) -> Int? { u.port ?? (u.scheme?.lowercased() == "https" ? 443 : 80) }
        return a.scheme?.lowercased() == b.scheme?.lowercased() && a.host()?.lowercased() == b.host()?.lowercased() && port(a) == port(b)
    }
}

/// Requests to a viewer's own server, as strict as the current app's (media_server.rs): plain http
/// is allowed, since most stand on the home network without a certificate, but an https one has to
/// be trusted by the system. Redirects aren't followed, and no proxy is used: a VPN's would catch
/// addresses only the home network knows.
public final class ServerNetwork: NSObject, HTTPClient, URLSessionTaskDelegate, Sendable {
    private let session: URLSession

    /// `timeout`: how long a server may stay silent.
    public init(timeout: TimeInterval = 30) {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = timeout
        c.timeoutIntervalForResource = 120
        c.waitsForConnectivity = false
        c.connectionProxyDictionary = [:]
        c.httpShouldSetCookies = false
        c.urlCache = nil
        session = URLSession(configuration: c)
    }

    deinit { session.finishTasksAndInvalidate() }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard let url = URL(string: request.url) else { throw ServerError.notAnAddress }
        var r = URLRequest(url: url)
        r.httpMethod = request.method
        r.httpBody = request.body
        for (k, v) in request.headers { r.setValue(v, forHTTPHeaderField: k) }
        let ready = r
        do {
            let (data, response) = try await RequestLog.shared.timing(request.url, kind: request.method) { try await session.data(for: ready, delegate: self) }
            return HTTPResponse(status: (response as? HTTPURLResponse)?.statusCode ?? 0, body: data)
        } catch let e as URLError {
            switch e.code {
            case .cancelled: throw CancellationError()
            case .serverCertificateUntrusted, .serverCertificateHasUnknownRoot, .serverCertificateHasBadDate, .serverCertificateNotYetValid,
                 .secureConnectionFailed: throw ServerError.certificate
            default: throw ServerError.unreachable
            }
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                           newRequest request: URLRequest) async -> URLRequest? { nil }
}

/// A server's address with what is needed to ask it.
struct ServerDoor: Sendable {
    let origin: String
    let http: any HTTPClient

    @discardableResult
    func ask(_ path: String, headers: [String: String]) async throws -> JSON { try await ask("GET", path, headers: headers) }

    @discardableResult
    func ask(_ method: String, _ path: String, headers: [String: String], body: JSON? = nil) async throws -> JSON {
        guard let url = ServerAddress.url(origin, path) else { throw ServerError.outsideAddress }
        var h = headers
        if body != nil { h["Content-Type"] = "application/json" }
        let r: HTTPResponse
        do { r = try await http.send(HTTPRequest(method, url.absoluteString, headers: h, body: body?.data)) } catch is Unreachable { throw ServerError.unreachable }
        if (300...399).contains(r.status) { throw ServerError.redirect }
        guard r.ok else { throw ServerError.status(r.status) }
        return r.json ?? .null
    }

    func url(_ path: String) throws -> String {
        guard let u = ServerAddress.url(origin, path) else { throw ServerError.outsideAddress }
        return u.absoluteString
    }
}

/// `a=b&c=d`, escaped.
func query(_ pairs: [(String, String)]) -> String { formEncoded(pairs) }

extension String {
    /// As one part of a path (`encodeURIComponent`).
    var pathPart: String { addingPercentEncoding(withAllowedCharacters: .alphanumerics.intersection(.init(charactersIn: Unicode.Scalar(0)..<Unicode.Scalar(128))).union(.init(charactersIn: "-_.!~*'()"))) ?? self }
}
