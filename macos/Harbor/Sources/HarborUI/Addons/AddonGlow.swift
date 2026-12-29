import CoreImage
import HarborKit
import SwiftUI

/// The colours of the directory's best starred addons, blurred over the top of Discover
/// (addons-mosaic-backdrop.tsx). Painted once into one small picture, so that scrolling costs nothing.
struct AddonGlow: View {
    let desk: AddonDesk

    var body: some View {
        ZStack {
            if let i = desk.glow {
                Image(decorative: i, scale: 1).resizable().interpolation(.high)
                    .mask { EllipticalGradient(colors: [.black, .clear], center: .top, startRadiusFraction: 0, endRadiusFraction: 0.85) }
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .ignoresSafeArea()
        .allowsHitTesting(false).accessibilityHidden(true)
        .task { await desk.paintGlow() }
    }

    /// Where each lies, as parts of the window.
    nonisolated private static let places: [(x: Double, y: Double)] = [(0.08, 0.04), (0.62, 0.10), (0.30, 0.18), (0.78, 0.32), (0.12, 0.44), (0.44, 0.52)]
    static let most = places.count

    /// A quarter of a window's size: it is blurred beyond any detail.
    nonisolated static func paint(_ logos: [(image: CGImage, seed: Int)]) -> CGImage? {
        let size = CGSize(width: 360, height: 225), whole = CGRect(origin: .zero, size: size)
        var out = CIImage(color: .clear).cropped(to: whole)
        for (l, at) in zip(logos, places) {
            let side = CGFloat(80 + l.seed % 5 * 10), box = CGRect(x: 0, y: 0, width: side, height: side)
            guard let c = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { continue }
            c.addEllipse(in: box)
            c.clip()
            c.draw(l.image, in: box)
            guard let disc = c.makeImage() else { continue }
            let one = CIImage(cgImage: disc)
                .applyingFilter("CIHueAdjust", parameters: [kCIInputAngleKey: Double((l.seed >> 5) % 60 - 30) * .pi / 180])
                .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.4])
                .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 12])
                .applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.24)])
                // Read from the bottom, as Core Image counts.
                .transformed(by: .init(translationX: at.x * size.width, y: size.height * (1 - at.y) - side))
            out = one.composited(over: out)
        }
        return CIContext(options: [.workingColorSpace: CGColorSpace(name: CGColorSpace.sRGB)!]).createCGImage(out, from: whole)
    }
}
