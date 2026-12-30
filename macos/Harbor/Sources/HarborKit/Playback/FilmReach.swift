import Foundation

/// A film on this device.
public struct FilmFile: FilmBytes {
    private let handle: FileHandle
    public init?(_ path: String) { guard let h = FileHandle(forReadingAtPath: path) else { return nil }; handle = h }

    public func read(_ from: Int, _ count: Int) async throws -> [UInt8] {
        guard from >= 0, count > 0 else { return [] }
        var out = [UInt8](repeating: 0, count: count), have = 0
        while have < count {
            let n = out.withUnsafeMutableBytes { pread(handle.fileDescriptor, $0.baseAddress! + have, count - have, off_t(from + have)) }
            guard n >= 0 else { throw CocoaError(.fileReadUnknown) }
            if n == 0 { break }
            have += n
        }
        return Array(out[0..<have])
    }
}

/// A film on the network, in parts, over connections that stay open: a new one for each picture would take
/// several times as long as the picture itself.
public final class FilmReach: NSObject, FilmBytes, URLSessionDataDelegate, @unchecked Sendable {
    public struct Refused: Error { public let status: Int }

    private struct Job { var data: [UInt8] = [], most: Int, from: Int, done: CheckedContinuation<[UInt8], any Error> }

    private let url: URL, headers: [String: String]
    private let lock = NSLock()
    private var jobs: [Int: Job] = [:]
    /// Where the address led to: asked for again, it would be led there each time.
    private var settled: URL?
    /// How long the film is, from the first answer: not every server minds being asked for more than there is.
    private var length: Int?
    private var session: URLSession!
    private var over = false
    private let use: Meter.Use?, meter: Meter

    public init?(_ address: String, headers: [String: String], connections: Int = 6, for use: Meter.Use? = nil, meter: Meter = .shared) {
        guard let url = URL(string: address), ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        self.url = url; self.use = use; self.meter = meter
        let (agent, _) = StreamSetup.http(headers)
        self.headers = headers.filter { !["user-agent", "range", "accept-encoding", "connection", "host"].contains($0.key.lowercased()) }
            .merging(["User-Agent": agent, "Accept-Encoding": "identity"]) { _, own in own }
        super.init()
        let c = URLSessionConfiguration.ephemeral
        c.httpMaximumConnectionsPerHost = connections
        c.timeoutIntervalForRequest = 12
        c.timeoutIntervalForResource = 40
        c.urlCache = nil
        c.httpShouldSetCookies = false
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        session = URLSession(configuration: c, delegate: self, delegateQueue: nil)
    }

    /// Ends what is on its way; nothing is read after.
    public func stop() { lock.withLock { over = true; session.invalidateAndCancel() } }

    public func read(_ from: Int, _ count: Int) async throws -> [UInt8] {
        let (known, length) = lock.withLock { (settled, length) }
        let count = length.map { min(count, $0 - from) } ?? count
        guard from >= 0, count > 0 else { return [] }
        do { return try await ask(known ?? url, from, count) } catch let r as Refused where known != nil && r.status != 416 {
            // Such an address is good for a while only.
            lock.withLock { if settled == known { settled = nil } }
            return try await ask(url, from, count)
        }
    }

    private func ask(_ url: URL, _ from: Int, _ count: Int) async throws -> [UInt8] {
        var r = URLRequest(url: url)
        for (k, v) in headers { r.setValue(v, forHTTPHeaderField: k) }
        r.setValue("bytes=\(from)-\(from + count - 1)", forHTTPHeaderField: "Range")
        // A session that has ended makes no more of them, and says so by crashing.
        guard let task = lock.withLock({ over ? nil : session.dataTask(with: r) }) else { throw CancellationError() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { c in
                lock.withLock { jobs[task.taskIdentifier] = Job(most: count, from: from, done: c) }
                task.resume()
            }
        } onCancel: { task.cancel() }
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let answer = response as? HTTPURLResponse, status = answer?.statusCode ?? 0
        let good = lock.withLock {
            guard let job = jobs[dataTask.taskIdentifier] else { return false }
            // A server that doesn't know parts sends the whole film: only its beginning is of use, and never more than was asked for.
            guard status == 206 || status == 200 && job.from == 0 else { return false }
            if length == nil { length = answer?.value(forHTTPHeaderField: "Content-Range").flatMap { $0.split(separator: "/").last }.flatMap { Int($0) } }
            if let to = response.url, to != url { settled = to }
            return true
        }
        if good { completionHandler(.allow) } else { finish(dataTask, .failure(Refused(status: status))); completionHandler(.cancel) }
    }

    public func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let full = lock.withLock {
            guard var job = jobs.removeValue(forKey: dataTask.taskIdentifier) else { return false }
            job.data.append(contentsOf: data)
            jobs[dataTask.taskIdentifier] = job
            return job.data.count > job.most
        }
        if full { finish(dataTask, nil); dataTask.cancel() }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) { meter.count(metrics, of: task, as: .film, for: use) }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) { finish(task, error.map { .failure($0) }) }

    private func finish(_ task: URLSessionTask, _ result: Result<[UInt8], any Error>?) {
        guard let job = lock.withLock({ jobs.removeValue(forKey: task.taskIdentifier) }) else { return }
        job.done.resume(with: result ?? .success(Array(job.data.prefix(job.most))))
    }
}
