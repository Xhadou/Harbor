import CoreImage
import HarborKit
import SwiftUI

/// What stands behind an addon's logo where it has no wide picture of its own, or that one can't be had:
/// the logo's colours, blurred beyond any shape. Painted once into one tiny picture, so that scrolling
/// costs nothing.
struct AddonWash: View {
    let addon: JSON.Object
    @State private var made: Made?

    private struct Made {
        let key: String
        let image: CGImage?
        let fetched: Bool
    }

    private final class Held { let image: CGImage; init(_ image: CGImage) { self.image = image } }
    @MainActor private static let kept: NSCache<NSString, Held> = { let c = NSCache<NSString, Held>(); c.countLimit = 160; return c }()
    /// As large as the logo on the card is read, so that both are one download and one picture.
    private static let pixels = ImageCache.bucket(104)

    private var id: String { AddonManager.idOf(addon) ?? "" }
    private var name: String { AddonManager.nameOf(addon) }
    private var pictures: [String] {
        AddonLooks.pictures(id: id, name: name, logo: AddonManager.logo(addon)) { Bundle.main.url(forResource: $0, withExtension: "png", subdirectory: "addon-logos")?.absoluteString }
    }

    var body: some View {
        let pictures = pictures, key = pictures.joined(separator: " ")
        let now = made?.key == key ? made : Self.kept.object(forKey: key as NSString).map { Made(key: key, image: $0.image, fetched: false) }
        let fade: AnyTransition = now?.fetched == true ? .opacity.animation(.easeOut(duration: 0.25)) : .identity
        ZStack {
            Theme.elevated
            if let image = now?.image {
                Image(decorative: image, scale: 1).resizable().interpolation(.high).transition(fade)
            } else if now != nil || pictures.isEmpty {
                let c = AddonLooks.colours(id: id, name: name)
                LinearGradient(colors: [Color(hex: c.from, alpha: 0.5), Color(hex: c.to, alpha: 0.3)], startPoint: .topLeading, endPoint: .bottomTrailing).transition(fade)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
        .task(id: key) {
            guard now == nil, !pictures.isEmpty else { return }
            for p in pictures {
                guard let logo = await ImageCache.shared.image(p, pixels: Self.pixels) else { continue }
                let image = await Task.detached(priority: .utility) { Self.paint(logo) }.value
                if Task.isCancelled { return }
                guard let image else { continue }
                Self.kept.setObject(Held(image), forKey: key as NSString)
                return made = Made(key: key, image: image, fetched: true)
            }
            if !Task.isCancelled { made = Made(key: key, image: nil, fetched: true) }
        }
    }

    nonisolated static func paint(_ logo: CGImage) -> CGImage? {
        let whole = CGRect(x: 0, y: 0, width: 96, height: 48), space = CGColorSpace(name: CGColorSpace.sRGB)!
        guard logo.width > 0, logo.height > 0,
              let c = CGContext(data: nil, width: 96, height: 48, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let k = max(whole.width / CGFloat(logo.width), whole.height / CGFloat(logo.height))
        let size = CGSize(width: CGFloat(logo.width) * k, height: CGFloat(logo.height) * k)
        c.draw(logo, in: CGRect(x: whole.midX - size.width / 2, y: whole.midY - size.height / 2, width: size.width, height: size.height))
        guard let filled = c.makeImage() else { return nil }
        let out = CIImage(cgImage: filled).clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 14])
            .applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.3])
            .applyingFilter("CIColorMatrix", parameters: ["inputAVector": CIVector(x: 0, y: 0, z: 0, w: 0.6)])
            .cropped(to: whole)
        return CIContext(options: [.workingColorSpace: space]).createCGImage(out, from: whole)
    }
}
