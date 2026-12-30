import CoreGraphics
import Testing
@testable import HarborUI

@Suite struct LogoToneTests {
    private func logo(_ paint: (CGContext) -> Void) -> CGImage {
        let c = CGContext(data: nil, width: 400, height: 120, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        paint(c)
        return c.makeImage()!
    }

    @Test func onlyLetteringThatIsAllBlackCounts() {
        func fill(_ c: CGContext, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ x: CGFloat, _ w: CGFloat) {
            c.setFillColor(CGColor(srgbRed: r, green: g, blue: b, alpha: 1)); c.fill(CGRect(x: x, y: 20, width: w, height: 80))
        }
        #expect(LogoTone.isBlack(logo { fill($0, 0, 0, 0, 20, 300) }))
        #expect(LogoTone.isBlack(logo { fill($0, 0.1, 0.1, 0.12, 20, 300) }))
        #expect(!LogoTone.isBlack(logo { fill($0, 1, 1, 1, 20, 300) }))
        #expect(!LogoTone.isBlack(logo { fill($0, 0.6, 0, 0, 20, 300) }))
        // Black inside a ring of colour, as Dune's is.
        #expect(!LogoTone.isBlack(logo { fill($0, 1, 0.6, 0.1, 20, 300); fill($0, 0, 0, 0, 60, 220) }))
        #expect(!LogoTone.isBlack(logo { _ in }))
    }

    @Test func theEmptyMarginIsCutAway() {
        let cut = LogoCut.cut(logo { $0.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)); $0.fill(CGRect(x: 100, y: 70, width: 200, height: 30)) })
        // A pixel on each side is let be.
        #expect((200...204).contains(cut.width) && (30...34).contains(cut.height))
        #expect(LogoCut.cut(cut).height == cut.height)
        let empty = logo { _ in }
        #expect(LogoCut.cut(empty).width == empty.width)
    }
}
