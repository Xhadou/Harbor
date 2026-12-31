import CoreGraphics
import Foundation
import ImageIO
import Testing
@testable import HarborUI

@MainActor
struct LeanPicturesTests {
    @Test func aBigPictureIsDecodedAtTheScreensOwnDots() {
        // 1440 points of window at 95%, two dots to a point: 2736, and the next size up.
        #expect(HeroView.picturePixels(width: 1440, height: 560, perPoint: 1.9, full: true) == 2752)
        // Never more than was asked for before.
        #expect(HeroView.picturePixels(width: 2560, height: 900, perPoint: 2, full: true) == 3840)
        #expect(HeroView.picturePixels(width: 1440, height: 560, perPoint: 2, full: false) == 2560)
        // A narrow window: a wide picture fills it from its height.
        #expect(HeroView.picturePixels(width: 800, height: 500, perPoint: 2, full: true) == 2432)
    }

    @Test func whatIsUnpackedLiesRoundTheFingerAndTheFilm() {
        let places = Array(0..<900)
        let wanted = SeekPictures.wanted(finger: 600, film: 10, in: places)
        #expect(wanted.first == 600)
        #expect(wanted.count == SeekPictures.roundFinger + SeekPictures.roundFilm)
        #expect(wanted.allSatisfy { abs($0 - 600) <= 12 || $0 <= 17 })
        #expect(SeekPictures.wanted(finger: nil, film: nil, in: places).isEmpty)
        #expect(Set(SeekPictures.wanted(finger: 5, film: 5, in: places)).count == SeekPictures.roundFinger)
    }

    @Test func onlyAFewStayUnpackedAndThereIsAlwaysOneToShow() async throws {
        let pictures = SeekPictures(), jpeg = try Self.jpeg()
        for i in 0..<200 { pictures.take(jpeg, at: Double(i * 2)) }
        #expect(pictures.picture(near: 300) != nil)
        for at in [0.0, 100, 200, 300, 398] {
            #expect(pictures.picture(near: at) != nil)
            for _ in 0..<50 { try await Task.sleep(for: .milliseconds(10)) }
            #expect(pictures.unpackedCount > 0 && pictures.unpackedCount <= SeekPictures.mostUnpacked)
        }
    }

    private static func jpeg() throws -> Data {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let place = try #require(CGContext(data: nil, width: 32, height: 18, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue))
        let out = NSMutableData()
        let file = try #require(CGImageDestinationCreateWithData(out, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(file, try #require(place.makeImage()), nil)
        #expect(CGImageDestinationFinalize(file))
        return out as Data
    }
}
