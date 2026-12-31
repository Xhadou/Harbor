import Foundation

/// One request as the clients make it. The URL can hold a key (TMDB's), so it is never logged.
public struct HTTPRequest: Sendable {
    public var method: String
    public var url: String
    public var headers: [String: String]
    public var body: Data?
    /// Seconds the server may take, where that is more than usual.
    public var patience: Double?
    /// The most bytes taken of an answer. One that is longer is cut off and counts as none.
    public var most: Int?

    public init(_ method: String = "GET", _ url: String, headers: [String: String] = [:], body: Data? = nil) {
        self.method = method; self.url = url; self.headers = headers; self.body = body
    }

    /// A JSON body, with its content type.
    public static func json(_ method: String = "POST", _ url: String, _ body: JSON, headers: [String: String] = [:]) -> HTTPRequest {
        var h = headers
        h["Content-Type"] = "application/json; charset=utf-8"
        return HTTPRequest(method, url, headers: h, body: body.data)
    }

    /// A form-encoded body (OkHttp's FormBody: spaces as `%20`).
    public static func form(_ url: String, _ fields: [(String, String)], headers: [String: String] = [:]) -> HTTPRequest {
        var h = headers
        h["Content-Type"] = "application/x-www-form-urlencoded"
        return HTTPRequest("POST", url, headers: h, body: Data(formEncoded(fields).utf8))
    }

    public var bodyText: String { body.map { String(decoding: $0, as: UTF8.self) } ?? "" }
}

public struct HTTPResponse: Sendable {
    public var status: Int
    public var body: Data
    /// The seconds the server asks to be left alone for.
    public var retryAfter: Int?

    public init(status: Int, body: Data, retryAfter: Int? = nil) { self.status = status; self.body = body; self.retryAfter = retryAfter }
    public init(_ status: Int, _ text: String) { self.init(status: status, body: Data(text.utf8)) }

    public var ok: Bool { (200...299).contains(status) }
    public var text: String { String(decoding: body, as: UTF8.self) }
    /// The body as JSON; nil when it is not (an HTML error page, say).
    public var json: JSON? { try? JSON(parsing: body) }
}

/// The server was not reached: no connection, a timeout, a refused TLS handshake. Never carries the URL.
public struct Unreachable: Error, Sendable {
    public init() {}
}

/// How every client in HarborKit talks to the network, so tests hand in canned answers. Any
/// status is an answer; only a server that could not be reached throws, as `Unreachable`.
public protocol HTTPClient: Sendable {
    func send(_ request: HTTPRequest) async throws -> HTTPResponse
    /// What it remembers of Harbor's title service. A stand-in for the network has one of its own.
    var titleService: TitleService { get }
}

extension HTTPClient {
    public var titleService: TitleService { .shared }
}

/// The real network, with the TV app's timeouts (10 s to connect, 25 s to read).
public struct URLSessionHTTP: HTTPClient {
    private let given: URLSession?
    /// One of each for every client, so a connection one of them opened serves the next. They are never invalidated.
    private static let usual = make(.unwritten, seconds: 60)
    private static let patient = make(.unwritten, seconds: 130, quiet: 130)
    /// The only one whose answers are written to disk.
    private static let open = make(.default, seconds: 60)

    private static func make(_ c: URLSessionConfiguration, seconds: Double, quiet: Double = 25) -> URLSession {
        c.timeoutIntervalForRequest = quiet
        c.timeoutIntervalForResource = seconds
        c.waitsForConnectivity = false
        return .counted(c)
    }

    public init(session: URLSession? = nil) { given = session }

    func session(for request: HTTPRequest) -> URLSession {
        if request.patience != nil { return Self.patient }
        return given ?? (Self.isAnybodys(request) ? Self.open : Self.usual)
    }

    /// Whether an answer may be written to disk, where its address, headers and body go with it in the open. Only
    /// Cinemeta's and Harbor's titles, which ask for no sign-in or key: never an account, a debrid service, a tracker
    /// or an addon. What was searched for isn't written down either, nor a list of the titles somebody follows.
    static func isAnybodys(_ request: HTTPRequest) -> Bool {
        guard request.method == "GET", request.body == nil, let url = URLComponents(string: request.url), url.scheme == "https",
              url.query == nil, url.user == nil, url.password == nil,
              !request.headers.keys.contains(where: { ["authorization", "cookie"].contains($0.lowercased()) }),
              !url.path.contains("/search="), !url.path.contains("Ids=") else { return false }
        switch url.host {
        case "v3-cinemeta.strem.io", "cinemeta-catalogs.strem.io": return true
        case URLComponents(string: harborTitles)?.host, URLComponents(string: harborService)?.host: return url.path.hasPrefix("/titles/")
        default: return false
        }
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse { try await NearDoor.shared.ask(request, exchange) }

    private func exchange(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard let url = URL(string: request.url) else { throw Unreachable() }
        var r = URLRequest(url: url)
        r.httpMethod = request.method
        r.httpBody = request.body
        for (k, v) in request.headers { r.setValue(v, forHTTPHeaderField: k) }
        do {
            if let p = request.patience { r.timeoutInterval = p }
            let ready = r
            let (data, response) = try await RequestLog.shared.timing(request.url, kind: request.method) {
                let session = session(for: request)
                guard let most = request.most else { return try await session.data(for: ready) }
                let (bytes, response) = try await session.bytes(for: ready)
                var data = Data()
                for try await b in bytes {
                    guard data.count < most, response.expectedContentLength <= most else { bytes.task.cancel(); throw URLError(.dataLengthExceedsMaximum) }
                    data.append(b)
                }
                return (data, response)
            }
            let r = response as? HTTPURLResponse
            return HTTPResponse(status: r?.statusCode ?? 0, body: data, retryAfter: r?.value(forHTTPHeaderField: "Retry-After").flatMap { Int($0) })
        } catch is CancellationError {
            throw CancellationError()
        } catch let e as URLError where e.code == .cancelled {
            throw CancellationError()
        } catch {
            throw Unreachable()
        }
    }
}

extension HTTPClient {
    /// The body of a successful GET; anything else throws (Net.get).
    func get(_ url: String, headers: [String: String] = [:]) async throws -> Data {
        let r = try await send(HTTPRequest("GET", url, headers: headers))
        guard r.ok else { throw HTTPStatus(status: r.status) }
        return r.body
    }

    /// The JSON object a successful GET answers with.
    func getObject(_ url: String, headers: [String: String] = [:], patience: Double? = nil) async throws -> JSON.Object {
        var q = HTTPRequest("GET", url, headers: headers)
        q.patience = patience
        let r = try await send(q)
        guard r.ok else { throw HTTPStatus(status: r.status) }
        guard let o = try JSON(parsing: r.body).object else { throw HTTPStatus(status: 200) }
        return o
    }
}

/// A server that answered, but not with success.
public struct HTTPStatus: Error, Sendable {
    public let status: Int
}
