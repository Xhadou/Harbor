import Foundation
import HarborKit
import Testing
import UIKit
@testable import HarborPhone

@MainActor
struct MarkTests {
    /// The app as it was built beside these tests: what its build put into it.
    private static let app = Bundle(for: Drawn.self).bundleURL.deletingLastPathComponent().appending(path: "Harbor.app")

    @Test(arguments: StreamingService.all) func everyServiceHasItsMark(_ s: StreamingService) throws {
        let mark = try #require(System.picture(at: Self.app.appending(path: "Lists/services/\(s.logo)")), "\(s.name) has no mark")
        // Not an empty one, nor one with most of it cut off: ink reaches into its left, middle and right thirds.
        let w = 90, h = 40
        var ink = [UInt8](repeating: 0, count: w * h)
        ink.withUnsafeMutableBytes { b in
            CGContext(data: b.baseAddress, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue)?
                .draw(mark.cgImage!, in: CGRect(x: 0, y: 0, width: w, height: h))
        }
        for third in 0..<3 { #expect((0..<h).contains { y in (third * 30..<(third + 1) * 30).contains { ink[y * w + $0] > 128 } }, "\(s.name), part \(third)") }
    }

    @Test func marksOfAllShapesTakeTheSameRoom() {
        let netflix = ServiceMark.size(CGSize(width: 480, height: 130), 25, within: 118), disney = ServiceMark.size(CGSize(width: 480, height: 261), 25, within: 118)
        #expect(abs(netflix.height - 25) < 0.5 && disney.height > 32)
        #expect(abs(netflix.width * netflix.height - disney.width * disney.height) < 2)
        // A long one keeps its shape within the tile.
        let roku = ServiceMark.size(CGSize(width: 480, height: 51), 25, within: 118)
        #expect(roku.width == 118 && abs(roku.width / roku.height - 480 / 51) < 0.01)
    }

    @Test func aMarkThatIsMissingLeavesTheName() async throws {
        // No app around these tests: no service has its mark here.
        let s = StreamingService.all[0]
        #expect(BundledArt.image("services/\(s.logo)") == nil)
        let window = Drawn(ServiceMark(service: s, width: 118).background(.blue), CGSize(width: 300, height: 100))
        #expect(await window.shows { $0.blue > 200 })
    }
}
