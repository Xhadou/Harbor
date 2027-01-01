import Foundation
import Network
import Synchronization

/// A web server on 127.0.0.1 that knows how many bytes it sent and was sent, headers and all. HarborPlayerTests links
/// to this file.
final class CountingServer: Sendable {
    struct Answer: Sendable {
        var status = 200
        var headers: [String: String] = [:]
        var body = Data()
        /// Hangs up after this many bytes of the body.
        var cut: Int?
        /// Sends this much of the body and then nothing, the connection open: what was sent has all arrived once the
        /// other side has this much.
        var stall: Int?
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "counting", attributes: .concurrent)
    private let tally = Mutex((sent: 0, received: 0, body: 0, paths: [String]()))
    /// Bytes a second for each connection; nil sends all of it at once.
    private let rate: Int?
    let origin: String

    var sent: Int { tally.withLock { $0.sent } }
    var received: Int { tally.withLock { $0.received } }
    var paths: [String] { tally.withLock { $0.paths } }

    init(rate: Int? = nil, _ answer: @escaping @Sendable (_ path: String, _ headers: [String: String]) -> Answer) async throws {
        self.rate = rate
        let p = NWParameters.tcp
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: p)
        let handler = Mutex<(@Sendable (NWConnection) -> Void)?>(nil)
        listener.newConnectionHandler = { c in handler.withLock(\.self)?(c) }
        let (states, state) = AsyncStream.makeStream(of: NWListener.State.self)
        listener.stateUpdateHandler = { state.yield($0) }
        listener.start(queue: queue)
        for await s in states {
            if case .ready = s { break }
            if case let .failed(e) = s { throw e }
        }
        origin = "http://127.0.0.1:\(listener.port!.rawValue)"
        handler.withLock { $0 = { [weak self] c in self.map { c.start(queue: $0.queue); $0.read(c, Data(), answer) } } }
    }

    deinit { listener.cancel() }

    /// The part of `bytes` that is asked for.
    static func file(_ bytes: Data, _ headers: [String: String]) -> Answer {
        var h = ["Accept-Ranges": "bytes", "Content-Type": "application/octet-stream"]
        guard let r = headers["range"]?.wholeMatch(of: /bytes=(\d+)-(\d*)/), let from = Int(r.1), from < bytes.count else { return Answer(headers: h, body: bytes) }
        let to = min(Int(r.2) ?? .max, bytes.count - 1)
        h["Content-Range"] = "bytes \(from)-\(to)/\(bytes.count)"
        return Answer(status: 206, headers: h, body: bytes[bytes.startIndex + from ... bytes.startIndex + to])
    }

    private func read(_ c: NWConnection, _ before: Data, _ answer: @escaping @Sendable (String, [String: String]) -> Answer) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, ended, error in
            guard let self else { return c.cancel() }
            tally.withLock { $0.received += data?.count ?? 0 }
            let all = before + (data ?? Data())
            guard let end = all.range(of: Data("\r\n\r\n".utf8)) else { return ended || error != nil ? c.cancel() : read(c, all, answer) }
            let lines = String(decoding: all[..<end.lowerBound], as: UTF8.self).components(separatedBy: "\r\n")
            var headers: [String: String] = [:]
            for l in lines.dropFirst() { if let i = l.firstIndex(of: ":") { headers[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces) } }
            guard all[end.upperBound...].count >= Int(headers["content-length"] ?? "0") ?? 0 else { return ended || error != nil ? c.cancel() : read(c, all, answer) }
            let path = lines[0].split(separator: " ").dropFirst().first.map(String.init) ?? "/"
            tally.withLock { $0.paths.append(path) }
            let a = answer(path, headers)
            var head = "HTTP/1.1 \(a.status) Said\r\nContent-Length: \(a.body.count)\r\n"
            for (k, v) in a.headers { head += "\(k): \(v)\r\n" }
            send(c, Data((head + "\r\n").utf8), then: (a.cut ?? a.stall).map { a.body.prefix($0) } ?? a.body) { a.cut == nil ? self.read(c, Data(), answer) : c.cancel() }
        }
    }

    private func send(_ c: NWConnection, _ now: Data, then rest: Data, done: @escaping @Sendable () -> Void) {
        c.send(content: now, completion: .contentProcessed { [weak self] error in
            guard let self, error == nil else { return c.cancel() }
            tally.withLock { $0.sent += now.count }
            guard !rest.isEmpty else { return done() }
            let piece = rate.map { max(1, $0 / 50) } ?? 1 << 18
            let next = Data(rest.prefix(piece)), left = rest.dropFirst(piece)
            queue.asyncAfter(deadline: .now() + (rate == nil ? 0 : 0.02)) { self.send(c, next, then: left, done: done) }
        })
    }
}
