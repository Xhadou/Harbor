import Foundation
@testable import HarborKit
import Synchronization
import Testing

struct MeterTests {
    @Test func whatIsAtHomeCostsNothing() {
        for u in ["http://127.0.0.1:11470/a", "http://127.8.0.1", "http://[::1]:80/", "http://localhost:3000", "file:///a.mkv", "/Users/a/b.mkv", "http://10.1.2.3", "http://172.16.0.1", "http://172.31.255.1",
                  "http://192.168.1.5:32400/x", "http://169.254.3.4", "http://[fd12::1]/", "http://[fe80::1]/", "http://nas.local:8096", "http://NAS.LOCAL./", "http://[::ffff:192.168.1.2]/",
                  "https://192-168-1-5.abcdef.plex.direct:32400/library"] {
            #expect(!Meter.counts(URL(string: u)), "\(u)")
        }
        for u in ["https://example.com/a", "http://172.32.0.1", "http://11.0.0.1", "http://[2606:4700::1111]/", "https://local.example.com", "https://203-0-113-9.abcdef.plex.direct:32400/", "rtmp://live.example.com/x"] {
            #expect(Meter.counts(URL(string: u)), "\(u)")
        }
        #expect(!Meter.counts(nil))
    }

    @Test func manyThreadsLoseNothing() async {
        let m = Meter()
        await withTaskGroup(of: Void.self) { g in
            for i in 0 ..< 20 { g.addTask { for _ in 0 ..< 1000 { m.add(i % 2 == 0 ? .film : .other, received: 3, sent: 1) } } }
        }
        let all = m.take()
        #expect(all.map(\.use.kind) == [.film, .other])
        #expect(all.allSatisfy { $0.use.received == 30000 && $0.use.sent == 10000 && $0.use.network == .wifi })
        #expect(m.take().isEmpty)
    }

    @Test func midnightAndTheNetworkFallWhereTheyWere() {
        let c = Calendar.current, midnight = c.startOfDay(for: Date(timeIntervalSince1970: 1_798_000_000))
        let clock = Locked(midnight.addingTimeInterval(-2)), m = Meter(now: { clock.withLock { $0 } })
        let film = Meter.Use(id: "tt1", name: "A", profile: "p", quality: "1080p")
        m.add(.film, received: 5, for: film)
        clock.withLock { $0 = midnight.addingTimeInterval(1) }
        m.add(.film, received: 7, for: film)
        m.mobile = true
        m.add(.film, received: 11, for: film)
        // The clock is set back.
        clock.withLock { $0 = midnight.addingTimeInterval(-90000) }
        m.add(.film, received: 13, for: film)
        let all = m.take().map(\.use)
        #expect(Set(all.map(\.day)).count == 3)
        #expect(Set(all.map(\.received)) == [5, 7, 11, 13])
        #expect(Set(all.filter { $0.network == .mobile }.map(\.received)) == [11, 13])
        #expect(all.allSatisfy { $0.title == "tt1" && $0.profile == "p" && $0.quality == "1080p" })
    }
}

/// Each way of asking, against a server that knows what it sent.
struct CountedSessionTests {
    private static let bytes = Data((0 ..< 400_000).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) })

    private func server(rate: Int? = nil) async throws -> CountingServer {
        try await CountingServer(rate: rate) { path, headers in
            switch path {
            case "/there": .init(status: 302, headers: ["Location": "/file"], body: Data(count: 2000))
            case "/packed": .init(headers: ["Content-Encoding": "gzip", "Content-Type": "text/plain"], body: Self.packed)
            case "/cut": .init(body: Self.bytes, cut: 100_000)
            case "/stalls": .init(body: Self.bytes, stall: 100_000)
            case "/missing": .init(status: 404, body: Data(count: 5000))
            case "/kept": .init(headers: ["Cache-Control": "max-age=1000"], body: Data(count: 9000))
            default: CountingServer.file(Self.bytes, headers)
            }
        }
    }
    /// 1 MB of zeros as gzip has it.
    private static let packed: Data = {
        let raw = try! (Data(count: 1_000_000) as NSData).compressed(using: .zlib) as Data
        return Data([0x1f, 0x8b, 8, 0, 0, 0, 0, 0, 0, 3]) + raw + withUnsafeBytes(of: crc.littleEndian) { Data($0) } + withUnsafeBytes(of: UInt32(1_000_000).littleEndian) { Data($0) }
    }()
    private static let crc: UInt32 = {
        var c = UInt32.max
        for _ in 0 ..< 1_000_000 { for _ in 0 ..< 8 { c = c & 1 == 1 ? c >> 1 ^ 0xedb8_8320 : c >> 1 } }
        return ~c
    }()

    /// Metrics come a moment after the answer.
    private func counted(_ m: Meter, _ s: CountingServer, within: Double = 0.02, sourceLocation: SourceLocation = #_sourceLocation) async throws {
        var got: Int64 = 0, sent: Int64 = 0, still = 0
        for _ in 0 ..< 100 where still < 8 {
            try await Task.sleep(for: .milliseconds(50))
            let new = m.take().map(\.use)
            got += new.reduce(0) { $0 + $1.received }; sent += new.reduce(0) { $0 + $1.sent }
            still = new.isEmpty && got > 0 ? still + 1 : 0
        }
        let real = Double(s.sent), asked = Double(s.received)
        // What was asked is part of what it cost; "sent" is what peers were given.
        #expect(abs(Double(got) - real - asked) <= real * within + max(asked * 0.02, 10), "\(got) of \(s.sent) and \(s.received)", sourceLocation: sourceLocation)
        #expect(sent == 0, sourceLocation: sourceLocation)
    }

    private final class Own: NSObject, URLSessionDataDelegate {
        let meter: Meter?, counts: Bool
        init(_ meter: Meter?, counts: Bool = true) { self.meter = meter; self.counts = counts }
        func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) { meter?.count(metrics, of: task, as: .other) }
    }
    private final class Mute: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? { newRequest }
    }

    @Test(arguments: ["/file", "/there", "/packed", "/missing"]) func dataFor(_ path: String) async throws {
        let s = try await server(), m = Meter(home: true), session = URLSession.counted(.ephemeral, meter: m)
        _ = try await session.data(for: URLRequest(url: URL(string: s.origin + path)!))
        try await counted(m, s)
    }

    @Test func aRequestWithABody() async throws {
        let s = try await server(), m = Meter(home: true), session = URLSession.counted(.ephemeral, meter: m)
        var r = URLRequest(url: URL(string: s.origin + "/file")!)
        r.httpMethod = "POST"; r.httpBody = Data(count: 30000)
        _ = try await session.data(for: r)
        try await counted(m, s)
    }

    @Test func bytesFor() async throws {
        let s = try await server(), m = Meter(home: true), session = URLSession.counted(.ephemeral, meter: m)
        let (b, _) = try await session.bytes(for: URLRequest(url: URL(string: s.origin + "/there")!))
        var n = 0
        for try await _ in b { n += 1 }
        #expect(n == Self.bytes.count)
        try await counted(m, s)
    }

    @Test func aDownload() async throws {
        let s = try await server(), m = Meter(home: true), session = URLSession.counted(.ephemeral, meter: m)
        let (f, _) = try await session.download(from: URL(string: s.origin + "/file")!)
        try? FileManager.default.removeItem(at: f)
        try await counted(m, s)
    }

    /// A task with a delegate of its own still tells the session's, which counts it once.
    @Test func aTaskWithItsOwnDelegate() async throws {
        let s = try await server(), m = Meter(home: true), session = URLSession.counted(.ephemeral, meter: m)
        _ = try await session.data(for: URLRequest(url: URL(string: s.origin + "/there")!), delegate: Mute())
        let (b, _) = try await session.bytes(for: URLRequest(url: URL(string: s.origin + "/file")!), delegate: Mute())
        for try await _ in b {}
        try await counted(m, s)
    }

    @Test func aSessionWithItsOwnDelegate() async throws {
        let s = try await server(), m = Meter(home: true), session = URLSession(configuration: .ephemeral, delegate: Own(m), delegateQueue: nil)
        session.dataTask(with: URL(string: s.origin + "/file")!).resume()
        try await counted(m, s)
    }

    /// The timeline's pictures: many small parts, and an end in the middle of one.
    @Test func theFilmsPictures() async throws {
        let s = try await server(), m = Meter(home: true), use = Meter.Use(id: "tt1", name: "A", profile: "p")
        let reach = try #require(FilmReach(s.origin + "/there", headers: [:], for: use, meter: m))
        for from in [0, 50_000, 300_000] { #expect(try await reach.read(from, 9000).count == 9000) }
        reach.stop()
        try await Task.sleep(for: .milliseconds(300))
        let all = m.take().map(\.use)
        #expect(all.allSatisfy { $0.kind == .film && $0.title == "tt1" })
        #expect(abs(all.reduce(0) { $0 + $1.received } - Int64(s.sent + s.received)) <= 10)
    }

    @Test(arguments: ["cancel", "invalidate", "bytes"]) func oneThatIsStopped(_ how: String) async throws {
        // Stopped while the server is quiet. Stopped in full flow, what it had sent and this side hadn't taken yet is
        // thrown away, and how much that is depends on how busy the machine is.
        let s = try await server(), m = Meter(home: true), url = URL(string: s.origin + "/stalls")!
        if how == "bytes" {
            let (b, _) = try await URLSession.counted(.ephemeral, meter: m).bytes(from: url)
            var n = 0
            for try await _ in b { n += 1; if n == 100_000 { b.task.cancel(); break } }
        } else {
            let session = URLSession(configuration: .ephemeral, delegate: Own(m), delegateQueue: nil), t = session.dataTask(with: url)
            t.resume()
            let end = ContinuousClock.now + .seconds(20)
            while t.countOfBytesReceived < 100_000 { try #require(ContinuousClock.now < end); try await Task.sleep(for: .milliseconds(20)) }
            if how == "cancel" { t.cancel() } else { session.invalidateAndCancel() }
        }
        try await counted(m, s)
    }

    @Test func oneThatBreaksOff() async throws {
        let s = try await server(), m = Meter(home: true)
        _ = try? await URLSession.counted(.ephemeral, meter: m).data(from: URL(string: s.origin + "/cut")!)
        try await counted(m, s)
    }

    @Test func theCacheCostsNothing() async throws {
        let s = try await server(), m = Meter(home: true), c = URLSessionConfiguration.ephemeral
        c.urlCache = URLCache(memoryCapacity: 1 << 20, diskCapacity: 0)
        let session = URLSession.counted(c, meter: m), url = URL(string: s.origin + "/kept")!
        _ = try await session.data(from: url)
        _ = try await session.data(from: url)
        #expect(s.paths.count == 1)
        try await counted(m, s)
    }

    /// The clients as the app has them.
    @Test func thisDeviceIsLeftOut() async throws {
        let s = try await server(), m = Meter(), session = URLSession.counted(.ephemeral, meter: m)
        _ = try await session.data(from: URL(string: s.origin + "/file")!)
        try await Task.sleep(for: .milliseconds(300))
        #expect(m.take().isEmpty)
    }
}
