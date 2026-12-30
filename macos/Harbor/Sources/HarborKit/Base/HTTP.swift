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
    private let own: Own
    private var session: URLSession { own.session }
    private static let patient: URLSession = {
        let c = URLSessionConfiguration.default
        c.timeoutIntervalForRequest = 130
        c.timeoutIntervalForResource = 130
        c.waitsForConnectivity = false
        return .counted(c)
    }()
    /// A session with a delegate stays for good unless it is told that nothing more comes.
    private final class Own: Sendable {
        let session: URLSession, mine: Bool
        init(_ session: URLSession, mine: Bool) { self.session = session; self.mine = mine }
        deinit { if mine { session.finishTasksAndInvalidate() } }
    }

    public init(session: URLSession? = nil) {
        if let session {
            own = Own(session, mine: false)
        } else {
            let c = URLSessionConfiguration.default
            c.timeoutIntervalForRequest = 25
            c.timeoutIntervalForResource = 60
            c.waitsForConnectivity = false
            own = Own(.counted(c), mine: true)
        }
    }

    public func send(_ request: HTTPRequest) async throws -> HTTPResponse {
        guard let url = URL(string: request.url) else { throw Unreachable() }
        var r = URLRequest(url: url)
        r.httpMethod = request.method
        r.httpBody = request.body
        for (k, v) in request.headers { r.setValue(v, forHTTPHeaderField: k) }
        do {
            if let p = request.patience { r.timeoutInterval = p }
            let ready = r
            let (data, response) = try await RequestLog.shared.timing(request.url, kind: request.method) {
                let session = request.patience == nil ? session : Self.patient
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
