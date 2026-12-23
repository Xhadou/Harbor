import Foundation

public struct SubtitleAnswer: Sendable {
    public var status: Int
    public var headers: [String: String]
    public var body: Data

    public init(status: Int = 200, headers: [String: String] = [:], body: Data) {
        self.status = status; self.body = body
        self.headers = Dictionary(headers.map { ($0.lowercased(), $1) }) { a, _ in a }
    }

    var ok: Bool { (200...299).contains(status) }
    var json: JSON? { try? JSON(parsing: body) }
    func header(_ name: String) -> String? { headers[name] }

    /// How long a provider wants to be left alone (rateLimitDelaySeconds).
    func pause(now: Date = .now) -> Double {
        if let r = header("retry-after").map(JS.trim), !r.isEmpty {
            if let s = Double(r), s >= 0 { return max(1, s.rounded(.up)) }
            if let d = JS.parseDate(r, timeZone: .gmt) { return max(1, (d / 1000 - now.timeIntervalSince1970).rounded(.up)) }
        }
        if let v = (header("ratelimit-reset") ?? header("x-ratelimit-reset")).flatMap({ Double($0) }), v >= 0 {
            let s = v > 10_000_000_000 ? v / 1000 : v
            return max(1, (s > 1_000_000_000 ? s - now.timeIntervalSince1970 : s).rounded(.up))
        }
        return 30
    }
}

/// The network as the subtitle providers use it: answers with their headers, a limit on their size,
/// and redirects that can't carry a key elsewhere or lead into the viewer's own network.
public protocol SubtitleHTTP: Sendable {
    func get(_ request: HTTPRequest, timeout: Double, limit: Int, local: Bool) async throws -> SubtitleAnswer
    /// Answers come from a test's own server, whose address is this Mac's.
    var isStandIn: Bool { get }
}

public extension SubtitleHTTP {
    var isStandIn: Bool { false }
}

public struct URLSessionSubtitleHTTP: SubtitleHTTP {
    /// For test runs: every provider's host answered by one local server, which gets the host as the
    /// first part of the path.
    let standIn: String?
    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    public init(standIn: String? = nil) { self.standIn = standIn }

    public var isStandIn: Bool { standIn != nil }

    public func get(_ request: HTTPRequest, timeout: Double, limit: Int, local: Bool) async throws -> SubtitleAnswer {
        var address = request.url
        if let standIn, let u = URLComponents(string: address), let host = u.host, SubtitleAddress.isPublic(host: host) {
            address = standIn + "/" + host + u.percentEncodedPath + (u.percentEncodedQuery.map { "?" + $0 } ?? "")
        }
        guard let url = URL(string: address) else { throw Unreachable() }
        var r = URLRequest(url: url, timeoutInterval: timeout)
        r.httpMethod = request.method
        r.httpBody = request.body
        for (k, v) in request.headers { r.setValue(v, forHTTPHeaderField: k) }
        let since = ContinuousClock.now
        do {
            let (bytes, response) = try await Self.session.bytes(for: r, delegate: Redirects(local: local || standIn != nil))
            guard let response = response as? HTTPURLResponse else { throw Unreachable() }
            if response.expectedContentLength > Int64(limit) { bytes.task.cancel(); throw SubtitleProblem.tooLarge }
            var body = Data()
            body.reserveCapacity(max(0, min(limit, Int(response.expectedContentLength))))
            for try await b in bytes {
                body.append(b)
                if body.count > limit { bytes.task.cancel(); throw SubtitleProblem.tooLarge }
            }
            RequestLog.shared.note(request.url, kind: request.method, since: since, status: response.statusCode, bytes: body.count)
            let headers = Dictionary(uniqueKeysWithValues: response.allHeaderFields.compactMap { k, v in (k as? String).map { ($0, "\(v)") } })
            return SubtitleAnswer(status: response.statusCode, headers: headers, body: body)
        } catch let p as SubtitleProblem {
            throw p
        } catch {
            RequestLog.shared.note(request.url, kind: request.method, since: since, status: nil, error: error)
            if Task.isCancelled { throw CancellationError() }
            // The error names the address, and SubDL's holds the viewer's key.
            throw Unreachable()
        }
    }

    private final class Redirects: NSObject, URLSessionTaskDelegate {
        let local: Bool
        init(local: Bool) { self.local = local }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? {
            guard let from = response.url, let to = request.url, let host = to.host, local || SubtitleAddress.isPublic(host: host),
                  !(from.scheme == "https" && to.scheme != "https") else { return nil }
            if from.host == to.host, from.port == to.port, from.scheme == to.scheme { return request }
            var clean = URLRequest(url: to, timeoutInterval: request.timeoutInterval)
            clean.setValue(request.value(forHTTPHeaderField: "User-Agent"), forHTTPHeaderField: "User-Agent")
            return clean
        }
    }
}
