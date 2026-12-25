import Foundation
import Network
import Synchronization

/// A film on 127.0.0.1 that comes a piece at a time, from any place in it, and may break off or be gone.
final class SlowFilm: Sendable {
    struct Way: Sendable {
        var size = 4 << 20, piece = 1 << 17, pause = Duration.milliseconds(20)
        var status = 200, kind = "video/x-matroska"
        /// The first answers end after so many bytes.
        var breaks: [Int] = []
        /// Knows no place in the film but its beginning.
        var plain = false
        /// Comes this far, and goes on once this is taken back.
        var holds: Int?
        /// Takes the question and says nothing.
        var mute = false
    }

    private let listener: NWListener
    private let way: Mutex<Way>
    /// The byte each request asked to go on from.
    private let asked = Mutex<[Int]>([])
    var requests: [Int] { asked.withLock(\.self) }
    let address: String

    /// Every byte says where it is.
    static func bytes(_ from: Int, _ to: Int) -> Data { Data((from..<to).map { UInt8(truncatingIfNeeded: $0 / 1000 + $0) }) }

    init(_ w: Way = Way()) async throws {
        way = Mutex(w)
        let p = NWParameters.tcp
        p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        listener = try NWListener(using: p)
        let (states, state) = AsyncStream.makeStream(of: NWListener.State.self)
        listener.stateUpdateHandler = { state.yield($0) }
        let handler = Mutex<(@Sendable (NWConnection) -> Void)?>(nil)
        listener.newConnectionHandler = { c in handler.withLock(\.self)?(c) }
        listener.start(queue: .global())
        for await s in states { if case .ready = s { break }; if case .failed(let e) = s { throw e } }
        address = "http://127.0.0.1:\(listener.port!.rawValue)/film.mkv"
        handler.withLock { $0 = { [weak self] c in c.start(queue: .global()); Task { await self?.answer(c) } } }
    }

    deinit { listener.cancel() }

    func change(_ edit: (inout Way) -> Void) { way.withLock { edit(&$0) } }

    private func answer(_ c: NWConnection) async {
        defer { c.cancel() }
        var head = Data()
        while head.range(of: Data("\r\n\r\n".utf8)) == nil {
            guard let more = await withCheckedContinuation({ f in c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { d, _, _, _ in f.resume(returning: d) } }) else { return }
            head += more
        }
        let (w, until) = way.withLock { w in (w, w.breaks.isEmpty ? w.size : w.breaks.removeFirst()) }
        let from = w.plain ? 0 : String(decoding: head, as: UTF8.self).firstMatch(of: /(?i)range: bytes=(\d+)-/).flatMap { Int($0.1) } ?? 0
        asked.withLock { $0.append(from) }
        while way.withLock(\.mute), c.state == .ready { try? await Task.sleep(for: .milliseconds(20)) }
        guard w.status == 200 else { return await send(c, "HTTP/1.1 \(w.status) No\r\nContent-Length: 0\r\nConnection: close\r\n\r\n") }
        let part = from > 0 ? "206 Partial Content\r\nContent-Range: bytes \(from)-\(w.size - 1)/\(w.size)" : "200 OK"
        await send(c, "HTTP/1.1 \(part)\r\nContent-Type: \(w.kind)\r\nContent-Length: \(w.size - from)\r\n\(w.plain ? "" : "Accept-Ranges: bytes\r\nETag: \"one\"\r\nLast-Modified: Wed, 01 Jan 2025 00:00:00 GMT\r\n")Connection: close\r\n\r\n")
        var at = from
        while at < until, c.state == .ready {
            while way.withLock({ $0.holds.map { at >= $0 } ?? false }), c.state == .ready { try? await Task.sleep(for: .milliseconds(5)) }
            let next = min(at + w.piece, until)
            await send(c, Self.bytes(at, next))
            at = next
            try? await Task.sleep(for: w.pause)
        }
        try? await Task.sleep(for: .milliseconds(100))
    }

    private func send(_ c: NWConnection, _ text: String) async { await send(c, Data(text.utf8)) }
    private func send(_ c: NWConnection, _ data: Data) async { await withCheckedContinuation { f in c.send(content: data, completion: .contentProcessed { _ in f.resume() }) } }
}
