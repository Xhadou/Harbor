import Foundation
import HarborKit
import Testing
@testable import HarborPlayer

/// What a film cost, against a server that knows what it sent. `HARBOR_TEST_COUNT` names a film of one's own to measure.
///
/// Run by itself (mac-tests.yml), and at no more than twice the speed: a busy machine can't keep up four times, and
/// more seconds pass than the film has.
@MainActor
@Suite(.serialized) struct CountTests {
    /// Sound without a picture: 1.5 MB a second, as a film of 12 Mbit/s.
    private nonisolated static let film: Data = {
        if let path = ProcessInfo.processInfo.environment["HARBOR_TEST_COUNT"], let d = try? Data(contentsOf: URL(filePath: path), options: .mappedIfSafe) { return d }
        let rate: UInt32 = 48000, channels: UInt16 = 8, size = Int(rate) * Int(channels) * 4 * 40
        func n<T: FixedWidthInteger>(_ v: T) -> Data { withUnsafeBytes(of: v.littleEndian) { Data($0) } }
        var d = Data("RIFF".utf8)
        d += n(UInt32(size + 36)); d += Data("WAVEfmt ".utf8); d += n(UInt32(16)); d += n(UInt16(1)); d += n(channels); d += n(rate)
        d += n(rate * UInt32(channels) * 4); d += n(channels * 4); d += n(UInt16(32)); d += Data("data".utf8); d += n(UInt32(size))
        return d + Data(count: size)
    }()
    private let use = Meter.Use(id: "tt1", name: "A film", profile: "p", quality: "1080p")

    private func server(rate: Int? = nil) async throws -> CountingServer { try await CountingServer(rate: rate) { _, h in CountingServer.file(Self.film, h) } }

    /// mpv's clock starts with the process's first player, and its first speed is taken over all the time since. On a
    /// new clock, seeing that figure a moment late counts the film's opening several times as large as it was.
    private func player(_ m: Meter) async throws -> Player {
        let p = Player(.headless, meter: m)
        try await Task.sleep(for: .seconds(2))
        return p
    }

    private func until(_ what: Comment, seconds: Double = 40, _ condition: () -> Bool) async throws {
        let end = ContinuousClock.now + .seconds(seconds)
        while !condition() { try #require(ContinuousClock.now < end, what); try await Task.sleep(for: .milliseconds(20)) }
    }

    /// Opened as the app opens a source.
    private func open(_ p: Player, _ s: CountingServer, start: Double? = nil) {
        for (k, v) in StreamSetup.options(StreamOpening(url: s.origin + "/film", headers: [:])) { p.set(k, v) }
        p.load(s.origin + "/film", start: start)
    }

    private func sum(_ m: Meter) -> (bytes: Int64, seconds: Double) { m.take().reduce(into: (0, 0)) { $0.0 += $1.use.received; $0.1 += $1.use.seconds } }

    private func check(_ s: CountingServer, _ got: Int64, _ name: String, within: Double = 0.05) {
        if ProcessInfo.processInfo.environment["HARBOR_TEST_COUNT"] != nil { print("MEASURED \(name): counted \(got) of \(s.sent) (\(String(format: "%+.2f", (Double(got) / Double(s.sent) - 1) * 100)) %), \(s.paths.count) requests") }
        #expect(abs(Double(got) - Double(s.sent)) <= Double(s.sent) * within, "\(name): \(got) of \(s.sent)")
    }

    @Test(arguments: [nil, 9_000_000]) func playedThrough(_ rate: Int?) async throws {
        let s = try await server(rate: rate), m = Meter(home: true), p = try await player(m)
        p.count(as: .init(.film, use))
        p.setSpeed(2)
        open(p, s)
        try await until("the end") { p.state.ended }
        await p.shutdown()
        let all = m.take()
        #expect(all.allSatisfy { $0.use.kind == .film && $0.use.title == "tt1" && $0.use.profile == "p" && $0.use.quality == "1080p" && $0.named?.name == "A film" })
        // As fast as it goes, most of the film is read within one of mpv's speeds, and how long that one lasted can only
        // be worked out from when it was seen: up to 11 % off has been measured, with nothing after it to even it out.
        // ReadCountTests holds bursts to 5 % where the clock is its own.
        check(s, all.reduce(0) { $0 + $1.use.received }, "played through, \(rate.map { "\($0 / 1_000_000) MB/s" } ?? "as fast as it goes")", within: rate == nil ? 0.15 : 0.05)
        let seconds = all.reduce(0) { $0 + $1.use.seconds }, length = try #require(p.state.duration)
        #expect(abs(seconds - length) < length * 0.1, "\(seconds) s of \(length)")
    }

    @Test func jumpedIn() async throws {
        let s = try await server(rate: 3_000_000), m = Meter(home: true), p = try await player(m)
        p.count(as: .init(.film, use))
        open(p, s)
        try await until("the film") { p.state.duration != nil && p.state.position > 1 }
        for to in [0.8, 0.3, 0.6] {
            p.seek(to: p.state.duration! * to)
            // mpv reads its way to a place that isn't far, and says so only once it is there.
            try await until("the place") { !p.state.seeking && abs(p.state.position - p.state.duration! * to) < 3 && p.state.position > p.state.duration! * to + 0.2 }
            try await Task.sleep(for: .seconds(2.4))
        }
        p.stop()
        await p.shutdown()
        check(s, sum(m).bytes, "jumped in")
    }

    @Test func thisDeviceCostsNothingUnlessItStandsForAnother() async throws {
        let s = try await server(), m = Meter(), p = Player(.headless, meter: m)
        func play(_ label: Meter.Label?) async throws -> (bytes: Int64, seconds: Double) {
            p.count(as: label)
            open(p, s, start: 0.1)
            try await Task.sleep(for: .seconds(2.5))
            p.stop()
            try await until("it to stop") { p.state.path == nil || p.state.loading == false }
            try await Task.sleep(for: .milliseconds(300))
            return sum(m)
        }
        #expect(try await play(nil) == (0, 0))
        #expect(try await play(.init(.film, use)) == (0, 0))
        let torrent = try await play(.init(.film, use, source: .engine))
        #expect(torrent.bytes == 0 && torrent.seconds > 1)
        let proxy = try await play(.init(.film, use, source: .proxy))
        #expect(proxy.bytes > 1_000_000 && proxy.seconds > 1)
        await p.shutdown()
    }
}
