import CoreGraphics
import Foundation
import HarborKit
@testable import HarborPhone
@testable import HarborPlayer
import ImageIO
import Testing

/// The pictures over the player's line. `Colours.mkv` is four seconds each of red, green, blue, yellow and white.
struct FilmPicturesTests {
    /// Red, green and blue in the middle of a picture.
    private func colour(_ p: FilmPicture?) throws -> [Int] {
        let data = try #require(p?.jpeg), source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(image.width == FilmPictures.wide)
        var dot = [UInt8](repeating: 0, count: 4)
        let c = try #require(CGContext(data: &dot, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        c.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return dot.prefix(3).map(Int.init)
    }

    /// Read from where the tests lie: the simulator sees the Mac's own files.
    private func film(_ name: String) throws -> FilmPictures {
        let file = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "Films/\(name).mkv").path
        try #require(FileManager.default.fileExists(atPath: file))
        return FilmPictures(file, headers: [:])
    }

    @Test(.timeLimit(.minutes(1))) func aPictureIsOfThePlaceItIsAskedFor() async throws {
        let film = try film("Colours")
        defer { film.stop() }
        var taken = film.taken.makeAsyncIterator()
        #expect(await film.picture(at: 10) == nil)
        let blue = await taken.next()
        #expect(blue?.seconds == 10)
        #expect(try colour(blue).map { $0 > 128 } == [false, false, true])
        // Forth and back again.
        _ = await film.picture(at: 14)
        #expect(try colour(await taken.next()).map { $0 > 128 } == [true, true, false])
        _ = await film.picture(at: 2)
        #expect(try colour(await taken.next()).map { $0 > 128 } == [true, false, false])
    }

    @Test(.timeLimit(.minutes(1))) func placesAreTakenOnceAndNoneThatAreKnown() async throws {
        let film = try film("Colours")
        defer { film.stop() }
        film.know([3])
        await film.prefetch([2, 6, 6.4, 10, 10.1], pointed: false, duration: nil, helpers: 0)
        var got: [Double] = []
        for await p in film.taken { got.append(p.seconds); if got.count == 2 { break } }
        #expect(got == [2, 10])
    }

    @Test(.timeLimit(.minutes(1))) func aFilmInHighRangeKeepsItsColours() async throws {
        let film = try film("ColoursHDR")
        defer { film.stop() }
        var taken = film.taken.makeAsyncIterator()
        _ = await film.picture(at: 10)
        let c = try colour(await taken.next())
        #expect(c[2] > c[0] + 40 && c[2] > c[1] + 40, "\(c)")
    }

    @Test(.timeLimit(.minutes(1))) func stoppedItEnds() async throws {
        let film = try film("Colours")
        await film.prepare()
        film.stop()
        for await _ in film.taken { Issue.record("a picture after the end") }
    }

    @Test func whatIsAskedForGoesFirst() {
        var w = FilmPictures.Work()
        w.places = [20, 40]
        w.asked = 100
        #expect(w.next()?.at == 100)
        #expect(w.next()?.at == 20)
        // Looked at again, it is taken again: the first time may have failed.
        w.asked = 100
        #expect(w.next()?.at == 100)
        #expect(w.next()?.at == 40)
        #expect(w.next() == nil)
    }

    // MARK: What the phone can spare

    private final class Asked: FilmCamera, @unchecked Sendable {
        let taken = AsyncStream<FilmPicture> { $0.finish() }
        var prepared = false, places: [Double] = [], duration: Double?
        func open() async -> Bool { true }
        func prepare() async { prepared = true }
        func picture(at seconds: Double) async -> Data? { nil }
        func prefetch(_ places: [Double], pointed: Bool, duration: Double?, helpers: Int) async { (self.places, self.duration) = (places, duration) }
        func place(for seconds: Double) -> Double { seconds + 1 }
        func stop() {}
    }

    @Test func onWiFiTheWholeFilmIsCovered() async {
        let asked = Asked(), camera = PhoneCamera(asked, local: false) { _ in .all }
        await camera.prepare()
        #expect(asked.prepared)
        await camera.prefetch([5, 15], pointed: false, duration: 7200, helpers: 2)
        #expect(asked.places == [5, 15] && asked.duration == 7200)
        #expect(camera.place(for: 5) == 6)
    }

    @Test func onMobileDataOnlyTheFingerCounts() async {
        let asked = Asked(), camera = PhoneCamera(asked, local: false) { _ in .finger }
        await camera.prepare()
        #expect(!asked.prepared)
        await camera.prefetch([5, 15, 25], pointed: false, duration: 7200, helpers: 2)
        #expect(asked.places.isEmpty)
        await camera.prefetch([5, 15, 25], pointed: true, duration: 7200, helpers: 2)
        #expect(asked.places == [5, 15] && asked.duration == nil)
    }

    @Test func theyLieEvenlyHoweverFew() {
        #expect(PicturePlaces.spread(over: 800, most: 7, apart: 30) == [400, 200, 600, 100, 300, 500, 700])
        // An episode of three minutes needs no more than these.
        #expect(PicturePlaces.spread(over: 180, most: 63, apart: 30) == [90, 45, 135])
        #expect(PicturePlaces.spread(over: 0, most: 63, apart: 30).isEmpty)
    }
}
