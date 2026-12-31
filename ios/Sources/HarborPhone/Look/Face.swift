import HarborKit
import SwiftUI

/// A profile's picture, or its letters on its colour.
struct Face: View {
    let profile: Profile
    var size: CGFloat = 96

    /// The one that is on this phone; one on the web is fetched as it is shown.
    static func picture(_ p: Profile) -> UIImage? {
        OwnPictures.shared.image(p.syncId) ?? p.avatar.flatMap { BundledAvatars.image($0) ?? LinkedPictures.inline($0).flatMap(UIImage.init(data:)) }
    }

    /// Whether its colour is seen at all: behind its letter, or through a picture that leaves room for it.
    static func showsColour(_ p: Profile) -> Bool {
        picture(p).map(letsThrough) ?? (p.avatar?.hasPrefix("http") != true)
    }

    /// Whether a twentieth of the round part or more is see-through.
    static func letsThrough(_ picture: UIImage) -> Bool {
        let n = 24
        guard let image = picture.cgImage, let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
        c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
        guard let dots = c.data?.assumingMemoryBound(to: UInt8.self) else { return false }
        var round = 0, open = 0
        for y in 0..<n { for x in 0..<n where hypot(Double(x) - 11.5, Double(y) - 11.5) < 11 { round += 1; if dots[(y * n + x) * 4 + 3] < 230 { open += 1 } } }
        return open * 20 >= round
    }

    var body: some View {
        ZStack {
            Color(css: profile.color)
            if let image = Self.picture(profile) {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let a = profile.avatar, a.hasPrefix("http") {
                Art(url: a, side: size)
            } else { Text(profile.name.prefix(1).uppercased()).font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(.white) }
        }
        .frame(width: size, height: size).clipShape(.circle).accessibilityHidden(true)
    }
}
