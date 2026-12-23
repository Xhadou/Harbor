import AppKit
import HarborKit
import Testing
@testable import HarborUI

/// Pictures a viewer brings for the seek bar and the buttons.
@Suite struct PictureChoiceTests {
    private static func file(_ name: String, _ data: Data) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)-\(name)")
        try data.write(to: url)
        return url
    }

    private static func picture(_ w: Int, _ h: Int, clear: Bool, _ type: NSBitmapImageRep.FileType) throws -> Data {
        let rep = try #require(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: clear ? 4 : 3, hasAlpha: clear, isPlanar: false,
                                                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try #require(rep.representation(using: type, properties: [:]))
    }

    @Test func isMadeSmallAndKeepsWhatIsClear() async throws {
        let clear = try Self.file("a.png", Self.picture(900, 300, clear: true, .png)), full = try Self.file("b.jpg", Self.picture(600, 600, clear: false, .jpeg))
        defer { for u in [clear, full] { try? FileManager.default.removeItem(at: u) } }
        let a = try await PictureChoice.seekPicture(clear, most: 128, quality: 0.9), b = try await PictureChoice.seekPicture(full, most: 128, quality: 0.9)
        #expect(a.hasPrefix("data:image/png;base64,") && b.hasPrefix("data:image/jpeg;base64,"))
        let small = try #require(DataImage.data(a).flatMap(NSBitmapImageRep.init(data:)))
        #expect(small.pixelsWide == 128 && (42...43).contains(small.pixelsHigh))
    }

    @Test func drawingsComeWithoutScripts() async throws {
        let svg = try Self.file("a.svg", Data(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 4 4" onload="x()"><script>y()</script><path d="M0 0h4v4z"/></svg>"#.utf8))
        defer { try? FileManager.default.removeItem(at: svg) }
        for kept in [try await PictureChoice.seekPicture(svg, most: 128, quality: 0.9), try await PictureChoice.icon(svg)] {
            let text = String(decoding: try #require(DataImage.data(kept)), as: UTF8.self)
            #expect(text.contains("<path") && !text.contains("script") && !text.contains("onload"))
            // An icon the layout keeps.
            var l = PlayerLayout.standard
            l.setIcon(.back, nil, kept)
            #expect(l.icon(.back) == kept)
        }
    }

    @Test func whatIsRefused() async throws {
        let text = try Self.file("a.png", Data("no picture".utf8)), long = try Self.file("b.svg", Data(repeating: 32, count: 600 * 1024)), gif = try Self.file("c.gif", Data(repeating: 0, count: 3_000_000))
        defer { for u in [text, long, gif] { try? FileManager.default.removeItem(at: u) } }
        for u in [text, long, gif] {
            await #expect(throws: PictureChoice.Refused.self) { try await PictureChoice.seekPicture(u, most: 128, quality: 0.9) }
            await #expect(throws: PictureChoice.Refused.self) { try await PictureChoice.icon(u) }
        }
    }
}
