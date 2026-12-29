import AVFoundation
import ImageIO
import Testing
@testable import HarborPlayer

@Suite struct CaptureTests {
    private let film = Bundle.module.url(forResource: "Test.Show.S01E02", withExtension: "mkv", subdirectory: "Fixtures")!
    private let folder = FileManager.default.temporaryDirectory.appending(path: "capture-\(UUID().uuidString)")

    private func made() throws -> URL { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); return folder }

    @Test func aClipIsAFilmThisMacPlays() async throws {
        let out = try made().appending(path: "clip.mp4")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(await ClipMaker.save(ClipOrder(url: film.path, start: 40, length: 2, output: out, options: [("sid", "no")])))
        let asset = AVURLAsset(url: out)
        #expect(try await abs(asset.load(.duration).seconds - 2) < 0.3)
        #expect(try await asset.loadTracks(withMediaType: .video).count == 1)
        #expect(try await asset.loadTracks(withMediaType: .audio).count == 1)
        #expect(try await asset.load(.isPlayable))
    }

    @Test func subtitlesOfAnotherFileAreDrawnIn() async throws {
        let folder = try made(), srt = folder.appending(path: "s.srt")
        defer { try? FileManager.default.removeItem(at: folder) }
        try "1\n00:00:00,000 --> 00:05:00,000\nMMMMMMMMMMMMMMMMMMMM\n".write(to: srt, atomically: true, encoding: .utf8)
        var pictures: [Double] = []
        for s in [nil, srt.path] {
            let out = folder.appending(path: "\(s == nil).mp4")
            #expect(await ClipMaker.save(ClipOrder(url: film.path, start: 40, length: 0.6, output: out, options: s == nil ? [("sid", "no")] : [], subtitle: s)))
            let maker = AVAssetImageGenerator(asset: AVURLAsset(url: out))
            pictures.append(brightness(try await maker.image(at: CMTime(seconds: 0.2, preferredTimescale: 600)).image))
        }
        #expect(pictures[1] > pictures[0] + 0.5)
    }

    /// The mean of the lower quarter.
    private func brightness(_ image: CGImage) -> Double {
        let w = image.width, h = image.height
        var bytes = [UInt8](repeating: 0, count: w * h)
        CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0)!
            .draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        let low = bytes[(w * h * 3 / 4)...]
        return Double(low.reduce(0) { $0 + Int($1) }) / Double(low.count)
    }

    @Test func aFilmThatIsNotThereLeavesNothing() async throws {
        let out = try made().appending(path: "clip.mp4")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(await !ClipMaker.save(ClipOrder(url: "/nowhere.mkv", start: 0, length: 2, output: out)))
        #expect(!FileManager.default.fileExists(atPath: out.path))
    }

    @Test func aGifKeepsItsTime() async throws {
        #expect(GifMaker.delays([0, 0.05, 0.1, 0.16]) == [0.05, 0.05, 0.06, 0.06])
        // Pictures taken 33.3 ms apart add up to a second all the same.
        let sum = GifMaker.delays((0...30).map { Double($0) / 30 }).dropLast().reduce(0, +)
        #expect(abs(sum - 1) < 0.011)
        #expect(GifMaker.delays([0, 9]).first == 0.5 && GifMaker.delays([0]) == [0.08])
        let maker = GifMaker(), out = try made().appending(path: "a.gif")
        defer { try? FileManager.default.removeItem(at: folder) }
        let player = await Player(.headless)
        await player.load(film.path, start: 40, paused: true)
        for i in 0..<3 {
            for _ in 0..<100 { if await player.run(["screenshot-to-file", maker.next().path, "video"]) == nil { break }; try await Task.sleep(for: .milliseconds(50)) }
            await maker.take(at: Double(i) / 10)
        }
        await player.shutdown()
        #expect(await maker.count == 3)
        #expect(await maker.write(to: out))
        let source = try #require(CGImageSourceCreateWithURL(out as CFURL, nil))
        let first = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        #expect(CGImageSourceGetCount(source) == 3 && first.width <= 640)
    }
}
