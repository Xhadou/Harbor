import CryptoKit
import Foundation

/// Why a playlist or guide didn't load, in the released app's words. Never holds the address.
public struct LiveFailure: Error, Sendable, Hashable {
    public var message: String
    public init(_ message: String) { self.message = message }

    static func http(_ status: Int) -> LiveFailure {
        switch status {
        case 401: LiveFailure("HTTP 401: bad username or password. Check the URL credentials with your provider.")
        case 403: LiveFailure("HTTP 403: your IP or device is blocked from this playlist. Some providers geo-restrict or device-limit accounts.")
        case 404: LiveFailure("HTTP 404: playlist URL not found on this server. Check the URL for typos.")
        case 429: LiveFailure("HTTP 429: provider is rate-limiting your account. Wait a minute and try again.")
        case 503: LiveFailure("HTTP 503: provider is refusing service right now. Most common cause: account is at its max-connections limit (other devices/players still logged in). Close other sessions, or contact your provider if the credentials are valid.")
        default: LiveFailure("HTTP \(status)")
        }
    }

    static func network(_ e: URLError) -> LiveFailure {
        switch e.code {
        case .timedOut: LiveFailure("Server did not respond (gave up after 30s). The provider may be rate-limiting your IP or down.")
        case .cannotFindHost, .dnsLookupFailed: LiveFailure("Could not resolve playlist hostname. Check the URL for typos.")
        case .cannotConnectToHost: LiveFailure("Playlist server refused the connection.")
        case .networkConnectionLost: LiveFailure("Playlist server reset the connection. Some providers reject generic clients; try with their official app to confirm credentials work.")
        default: LiveFailure("Network error: \(e.localizedDescription)")
        }
    }
}

/// What a server calls the copy it sent, to ask later whether it changed.
public struct LiveStamp: Sendable, Hashable {
    public var etag: String?
    public var modified: String?
    /// It didn't, and nothing was sent.
    public var unchanged: Bool
    public init(etag: String? = nil, modified: String? = nil, unchanged: Bool = false) { self.etag = etag; self.modified = modified; self.unchanged = unchanged }
}

/// How playlists and guides are fetched: in pieces as they arrive, so a large one is never held whole.
public protocol LiveTransport: Sendable {
    /// `receive` gets the pieces one after another; what it throws ends the transfer and comes out here.
    func fetch(_ request: HTTPRequest, idle: TimeInterval, total: TimeInterval, receive: @escaping @Sendable (Data) throws -> Void) async throws
    /// `fetch`, telling which copy came. With `If-None-Match` or `If-Modified-Since`, none may.
    func stamped(_ request: HTTPRequest, idle: TimeInterval, total: TimeInterval, receive: @escaping @Sendable (Data) throws -> Void) async throws -> LiveStamp
}

public struct URLSessionLive: LiveTransport {
    public init() {}

    public func fetch(_ request: HTTPRequest, idle: TimeInterval, total: TimeInterval, receive: @escaping @Sendable (Data) throws -> Void) async throws {
        _ = try await stamped(request, idle: idle, total: total, receive: receive)
    }

    public func stamped(_ request: HTTPRequest, idle: TimeInterval, total: TimeInterval, receive: @escaping @Sendable (Data) throws -> Void) async throws -> LiveStamp {
        guard LiveAddress.isWeb(request.url), let url = URL(string: request.url) else { throw LiveFailure("That does not look like a playlist URL. Use an http(s) M3U link or Xtream server.") }
        let conditional = request.headers["If-None-Match"] != nil || request.headers["If-Modified-Since"] != nil
        // Ignoring remote caches sends "no-cache", which some servers answer with the whole file.
        var r = URLRequest(url: url, cachePolicy: conditional ? .reloadIgnoringLocalCacheData : .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: idle)
        for (k, v) in request.headers { r.setValue(v, forHTTPHeaderField: k) }
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = idle
        config.timeoutIntervalForResource = total
        let watcher = Watcher(receive, conditional: conditional)
        // A session of its own: its queue is busy with the parsing.
        let session = URLSession(configuration: config, delegate: watcher, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: r), since = ContinuousClock.now
        func note(_ error: (any Error)?) {
            let status = (task.response as? HTTPURLResponse)?.statusCode
            RequestLog.shared.note(request.url, kind: request.method, since: since, status: status, error: error, bytes: error == nil ? Int(task.countOfBytesReceived) : -1)
        }
        do {
            try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { c in
                    watcher.done = c
                    task.resume()
                }
            } onCancel: { task.cancel() }
            note(nil)
        } catch { note(error); throw error }
        let answer = task.response as? HTTPURLResponse
        return LiveStamp(etag: answer?.value(forHTTPHeaderField: "ETag"), modified: answer?.value(forHTTPHeaderField: "Last-Modified"),
                         unchanged: conditional && answer?.statusCode == 304)
    }

    // Called on the session's one queue only; `done` is set before the task starts.
    private final class Watcher: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        var done: CheckedContinuation<Void, Error>?
        private let receive: @Sendable (Data) throws -> Void
        private var failure: Error?
        private var redirects = 0
        private let conditional: Bool

        init(_ receive: @escaping @Sendable (Data) throws -> Void, conditional: Bool) { self.receive = receive; self.conditional = conditional }

        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            redirects += 1
            let web = request.url.map { LiveAddress.isWeb($0.absoluteString) } ?? false
            completionHandler(redirects <= 5 && web ? request : nil)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if !(200...299).contains(status), !(conditional && status == 304) { failure = LiveFailure.http(status) }
            completionHandler(failure == nil ? .allow : .cancel)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            if failure != nil { return }
            do { try receive(data) } catch { failure = error; dataTask.cancel() }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) { Meter.shared.count(metrics, of: task, as: .live) }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            defer { done = nil }
            if let failure { done?.resume(throwing: failure); return }
            switch error {
            case nil: done?.resume()
            case let e as URLError where e.code == .cancelled: done?.resume(throwing: CancellationError())
            case let e as URLError: done?.resume(throwing: LiveFailure.network(e))
            case let e?: done?.resume(throwing: LiveFailure("Network error: \(e.localizedDescription)"))
            }
        }
    }
}

extension LiveTransport {
    /// One that knows nothing of copies: always the whole file.
    public func stamped(_ request: HTTPRequest, idle: TimeInterval, total: TimeInterval, receive: @escaping @Sendable (Data) throws -> Void) async throws -> LiveStamp {
        try await fetch(request, idle: idle, total: total, receive: receive)
        return LiveStamp()
    }

    /// A whole answer of at most `limit` bytes (bounded-response.ts).
    func bytes(_ url: String, agent: String = StreamSetup.userAgent, accept: String, limit: Int = 80 << 20) async throws -> [UInt8] {
        let held = Locked<[UInt8]>([])
        try await fetch(HTTPRequest("GET", url, headers: ["User-Agent": agent, "Accept": accept]), idle: 45, total: 300) { d in
            let n = held.withLock { $0.append(contentsOf: d); return $0.count }
            if n > limit { throw LiveFailure("Playlist response exceeds the \(limit >> 20) MB limit.") }
        }
        return held.withLock { let b = $0; $0 = []; return b }
    }
}

/// Files of what the playlists hold: every address in them carries the sign-in, so they are sealed with a
/// key from the Keychain.
public final class SealedFiles: Store {
    private let folder: URL
    private let key: SymmetricKey

    /// `secrets` keeps the key, made on first use.
    public init(folder: URL, secrets: Store) {
        self.folder = folder
        if let had = secrets.string("liveTvKey").flatMap({ Data(base64Encoded: $0) }), had.count == 32 {
            key = SymmetricKey(data: had)
        } else {
            key = SymmetricKey(size: .bits256)
            secrets.set(key.withUnsafeBytes { Data($0) }.base64EncodedString(), for: "liveTvKey")
        }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func file(_ name: String) -> URL { folder.appendingPathComponent(Data(name.utf8).map { String(format: "%02x", $0) }.joined()) }

    func read(_ name: String) -> Data? {
        guard let sealed = try? Data(contentsOf: file(name), options: .mappedIfSafe), let box = try? AES.GCM.SealedBox(combined: sealed) else { return nil }
        return try? AES.GCM.open(box, using: key)
    }

    @discardableResult
    func write(_ data: Data, _ name: String) -> Bool {
        guard let sealed = try? AES.GCM.seal(data, using: key).combined else { return false }
        return (try? sealed.write(to: file(name), options: .atomic)) != nil
    }

    public func string(_ key: String) -> String? { read(key).map { String(decoding: $0, as: UTF8.self) } }
    public func set(_ value: String, for key: String) { write(Data(value.utf8), key) }
    public func remove(_ key: String) { try? FileManager.default.removeItem(at: file(key)) }
    public var keys: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).compactMap { hex in
            let u = Array(hex.utf8)
            guard u.count % 2 == 0 else { return nil }
            var out: [UInt8] = []
            for i in stride(from: 0, to: u.count, by: 2) {
                guard let b = UInt8(String(decoding: u[i...(i + 1)], as: UTF8.self), radix: 16) else { return nil }
                out.append(b)
            }
            return String(decoding: out, as: UTF8.self)
        }
    }
}
