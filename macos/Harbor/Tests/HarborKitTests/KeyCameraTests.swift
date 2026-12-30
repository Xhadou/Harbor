import CoreGraphics
import Foundation
@testable import HarborKit
import ImageIO
import Network
import Testing

/// Pictures straight from a film's file. The films are four seconds each of red, black, blue, yellow and white, a key picture every two.
struct KeyCameraTests {
    private func path(_ name: String) throws -> String { try #require(Bundle.module.url(forResource: "Fixtures/Films/\(name)", withExtension: nil)).path }

    private func colour(_ jpeg: Data?) throws -> [Bool] {
        let data = try #require(jpeg), source = try #require(CGImageSourceCreateWithData(data as CFData, nil)), image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 480 && image.height == 200)
        var dot = [UInt8](repeating: 0, count: 4)
        let c = try #require(CGContext(data: &dot, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        c.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return dot.prefix(3).map { $0 > 100 }
    }

    @Test(arguments: ["film.mkv", "film.mp4", "open.mp4", "high.mkv"]) func theIndexKnowsEveryKeyPicture(_ name: String) async throws {
        let file = try #require(FilmFile(path(name))), index = try await FilmIndex.read(file)
        #expect(index.keys.map { ($0.seconds * 10).rounded() / 10 } == [0, 2, 4, 6, 8, 10, 12, 14, 16, 18])
        #expect(index.width == 480 && index.shownHeight == 200)
        #expect(index.nearest(to: 9.2) == 5 && index.nearest(to: 8.8) == 4 && index.nearest(to: 500) == 9 && index.nearest(to: -1) == 0)
        let decoder = try KeyDecoder(index)
        for (i, wanted) in [(0, [true, false, false]), (4, [false, false, true]), (6, [true, true, false]), (9, [true, true, true])] {
            // However little is read at first.
            for guess in [40, 256 << 10] {
                let p = try await decoder.picture(index.picture(i, of: file, guess: guess))
                #expect(try colour(p.jpeg) == wanted, "\(name) \(i)")
                #expect(!p.dark)
            }
        }
        #expect(try await decoder.picture(index.picture(3, of: file, guess: 4096)).dark)
    }

    /// Some say "12 by 5" where others say 1920 by 800.
    @Test func aShapeIsNotTakenForASize() async throws {
        let file = try #require(FilmFile(path("shape.mkv"))), index = try await FilmIndex.read(file)
        #expect(index.width == 480 && index.height == 202 && index.shownWidth == 12 && index.shownHeight == 5)
        let p = try await KeyDecoder(index).picture(index.picture(0, of: file, guess: 4096))
        let source = try #require(CGImageSourceCreateWithData(p.jpeg as CFData, nil)), image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == 480 && image.height == 200)
    }

    @Test func aFileWithoutAnIndexIsSaidToBeOne() async throws {
        let file = try #require(FilmFile(path("pieces.mp4")))
        await #expect(throws: FilmIndex.Failure.self) { try await FilmIndex.read(file) }
        for junk in [[UInt8](), Array("not a film at all".utf8), [0x1A, 0x45, 0xDF, 0xA3], [0x1A, 0x45, 0xDF, 0xA3, 0x84, 0, 0, 0, 0, 0x18, 0x53, 0x80, 0x67, 0xFF], [0, 0, 0, 9, 0x66, 0x74, 0x79, 0x70, 0, 0, 0, 0, 1, 0x6D, 0x6F, 0x6F, 0x76]] {
            await #expect(throws: (any Error).self) { try await FilmIndex.read(Bytes(junk)) }
        }
    }

    /// Cut off or with a byte changed anywhere, it fails or it works, and nothing else.
    @Test(arguments: ["film.mkv", "film.mp4"]) func aDamagedFileDoesNoHarm(_ name: String) async throws {
        let whole = try [UInt8](Data(contentsOf: URL(filePath: path(name))))
        var random = SystemRandomNumberGenerator()
        for i in 0..<400 {
            var b = whole
            if i % 4 == 0 { b.removeLast(Int.random(in: 1..<b.count, using: &random)) } else {
                for _ in 0..<(1 + i % 5) { b[(name == "film.mkv" ? 0 : b.count - 4000) + Int.random(in: 0..<4000, using: &random)] = UInt8.random(in: 0...255, using: &random) }
            }
            let file = Bytes(b)
            guard let index = try? await FilmIndex.read(file) else { continue }
            for k in index.keys.indices.prefix(12) { _ = try? await index.picture(k, of: file, guess: 512) }
        }
    }

    private struct Bytes: FilmBytes {
        let all: [UInt8]
        init(_ all: [UInt8]) { self.all = all }
        func read(_ from: Int, _ count: Int) async throws -> [UInt8] {
            guard from >= 0, from < all.count, count > 0 else { return [] }
            return Array(all[from..<min(all.count, from + min(count, all.count))])
        }
    }

    // MARK: The camera

    @Test(.timeLimit(.minutes(1))) func aBlackMomentGivesThePictureBesideIt() async throws {
        let camera = KeyCamera(try path("film.mkv"), headers: [:]) { nil }
        defer { camera.stop() }
        _ = await camera.picture(at: 4.1)
        var taken = camera.taken.makeAsyncIterator()
        let p = try #require(await taken.next())
        // Under the place that was asked for, with what is to be seen two seconds before.
        #expect(p.seconds == 4)
        #expect(try colour(p.jpeg) == [true, false, false])
        #expect(camera.place(for: 4.1) == 4)
    }

    @Test(.timeLimit(.minutes(1))) func anotherCameraTakesOverWhereThisOneCannot() async throws {
        let other = Other()
        let camera = KeyCamera(try path("pieces.mp4"), headers: [:]) { other }
        defer { camera.stop() }
        camera.know([7])
        await camera.prefetch([1, 2], pointed: true, duration: 20, helpers: 2)
        _ = await camera.picture(at: 3)
        var taken = camera.taken.makeAsyncIterator()
        #expect(await taken.next()?.jpeg == Data([9]))
        #expect(camera.place(for: 3.3) == 3.3)
        await camera.prefetch([5], pointed: true, duration: 20, helpers: 1)
        #expect(other.places == [5] && other.known == [7])
    }

    private final class Other: FilmCamera, @unchecked Sendable {
        let taken: AsyncStream<FilmPicture>, done: AsyncStream<FilmPicture>.Continuation
        var places: [Double] = [], known: Set<Int> = []
        init() { (taken, done) = AsyncStream.makeStream() }
        func open() async -> Bool { done.yield(FilmPicture(3, Data([9]))); return true }
        func prepare() async {}
        func picture(at seconds: Double) async -> Data? { nil }
        func prefetch(_ places: [Double], pointed: Bool, duration: Double?, helpers: Int) async { self.places = places }
        func know(_ places: Set<Int>) { known = places }
        func stop() { done.finish() }
    }

    @Test func whatIsLookedAtGoesFirstAndNothingTwice() async throws {
        let index = try await FilmIndex.read(try #require(FilmFile(path("film.mkv")))), limits = KeyCamera.Limits(most: 3, apart: 1, budget: 1000, together: 2)
        var s = KeyCamera.State()
        s.index = index; s.decoder = try KeyDecoder(index)
        // Nothing unasked before it is said that there is time for it.
        #expect(KeyCamera.next(&s, limits) == nil)
        (s.workers, s.near, s.duration, s.pointed) = (2, [2, 2.4, 6], 20, true)
        s.asked = 18; s.running = 3
        #expect(KeyCamera.next(&s, limits) == 9)
        #expect(KeyCamera.next(&s, limits) == nil)
        s.running = 0
        for wanted in [1, 3, 5, 2, 7] { let i = KeyCamera.next(&s, limits); #expect(i == wanted); s.had.insert(i ?? 0) }
        #expect(KeyCamera.next(&s, limits) == nil)
        // One there is from an earlier time isn't taken again.
        s.known = [4]; s.near = [8]
        #expect(KeyCamera.next(&s, limits) == nil)
        // Beyond what it may cost only what is near.
        s.laid = nil; s.had = []; s.known = []; s.spent = 1000; s.near = [16]
        #expect(KeyCamera.next(&s, limits) == 8)
        s.had = [8]
        #expect(KeyCamera.next(&s, limits) == nil)
    }

    @Test func itReadsAsMuchAsMostPicturesTake() {
        #expect(KeyCamera.guess([], width: 3840) == 640 << 10)
        #expect(KeyCamera.guess([100_000, 200_000, 300_000, 400_000, 2_000_000], width: 3840) == 2_500_000)
        #expect(KeyCamera.guess([1, 2, 3], width: 1920) == 64 << 10)
    }

    // MARK: Over the network

    /// Answers parts of a file after a moment, over connections that stay open. `/there` leads to `/film`.
    private final class Host: @unchecked Sendable {
        let listener: NWListener, bytes: Data, parts: Bool, lock = NSLock()
        private var led = 0, opened = 0, asked = 0, far = 0
        /// The last byte anybody asked for.
        var furthest: Int { lock.withLock { far } }
        var counts: (led: Int, opened: Int, asked: Int) { lock.withLock { (led, opened, asked) } }
        var port: UInt16 { listener.port!.rawValue }

        init(_ bytes: Data, parts: Bool = true) async throws {
            (self.bytes, self.parts) = (bytes, parts)
            let p = NWParameters.tcp
            p.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            listener = try NWListener(using: p)
            listener.newConnectionHandler = { [weak self] c in self?.lock.withLock { self?.opened += 1 }; c.start(queue: .global()); self?.serve(c, Data()) }
            await withCheckedContinuation { go in
                listener.stateUpdateHandler = { [listener] s in if case .ready = s { listener.stateUpdateHandler = nil; go.resume() } }
                listener.start(queue: .global())
            }
        }

        private func serve(_ c: NWConnection, _ before: Data) {
            c.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, end, _ in
                guard let self, let data, !end else { return }
                let all = before + data
                guard let text = String(data: all, encoding: .utf8), text.hasSuffix("\r\n\r\n") else { return self.serve(c, all) }
                self.lock.withLock { self.asked += 1 }
                var answer = Data()
                if text.hasPrefix("GET /there") {
                    self.lock.withLock { self.led += 1 }
                    answer = Data("HTTP/1.1 302 Found\r\nLocation: /film\r\nContent-Length: 0\r\n\r\n".utf8)
                } else if self.parts, let m = text.firstMatch(of: /(?i)range: bytes=(\d+)-(\d+)/), let a = Int(m.1), let z = Int(m.2), a < self.bytes.count {
                    self.lock.withLock { self.far = max(self.far, z) }
                    let part = self.bytes[a...min(z, self.bytes.count - 1)]
                    answer = Data("HTTP/1.1 206 Partial Content\r\nContent-Range: bytes \(a)-\(a + part.count - 1)/\(self.bytes.count)\r\nContent-Length: \(part.count)\r\n\r\n".utf8) + part
                } else { answer = Data("HTTP/1.1 200 OK\r\nContent-Length: \(self.bytes.count)\r\n\r\n".utf8) + self.bytes }
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.03) { [answer] in c.send(content: answer, completion: .contentProcessed { _ in self.serve(c, Data()) }) }
            }
        }
    }

    @Test(.timeLimit(.minutes(1))) func theWholeFilmIsTakenOverAFewConnections() async throws {
        let host = try await Host(Data(contentsOf: URL(filePath: path("film.mkv"))))
        defer { host.listener.cancel() }
        let camera = KeyCamera("http://127.0.0.1:\(host.port)/there", headers: [:], limits: .init(most: 60, apart: 1, budget: 1 << 20, together: 3)) { nil }
        defer { camera.stop() }
        await camera.prefetch([0], pointed: false, duration: 20, helpers: 2)
        var places = Set<Double>()
        for await p in camera.taken { #expect(p.jpeg != nil); places.insert(p.seconds); if places.count == 10 { break } }
        #expect(places == Set(stride(from: 0.0, to: 20, by: 2)))
        // Led to the film once, not for every picture; and no connection for each.
        #expect(host.counts.led == 1)
        #expect(host.counts.opened <= 5 && host.counts.asked >= 11, "\(host.counts)")
    }

    @Test func nothingIsAskedForBehindTheEnd() async throws {
        let host = try await Host(Data(repeating: 7, count: 5000))
        defer { host.listener.cancel() }
        let reach = try #require(FilmReach("http://127.0.0.1:\(host.port)/film", headers: [:]))
        defer { reach.stop() }
        #expect(try await reach.read(0, 100).count == 100)
        #expect(try await reach.read(4900, 1 << 20).count == 100)
        #expect(try await reach.read(5000, 10).isEmpty)
        #expect(host.counts.asked == 2 && host.furthest == 4999)
    }

    @Test func aHostThatKnowsNoPartsIsNotReadToTheEnd() async throws {
        let host = try await Host(Data(repeating: 7, count: 5000), parts: false)
        defer { host.listener.cancel() }
        let reach = try #require(FilmReach("http://127.0.0.1:\(host.port)/film", headers: [:]))
        #expect(try await reach.read(0, 100).count == 100)
        await #expect(throws: FilmReach.Refused.self) { try await reach.read(1000, 100) }
        reach.stop()
        await #expect(throws: (any Error).self) { try await reach.read(0, 100) }
    }
}
