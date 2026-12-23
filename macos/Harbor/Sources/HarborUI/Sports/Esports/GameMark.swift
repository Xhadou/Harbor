import HarborKit
import SwiftUI

/// A game's word mark at what is drawn of it: publishers leave very different empty margins (EsportsGameLogo in esports-image.tsx).
struct GameMark: View {
    let title: SportsData.EsportsTitle
    let width: CGFloat
    let height: CGFloat
    /// All in the colour of the words beside it.
    var plain = false
    @State private var image: CGImage?
    @State private var none = false
    @Environment(\.artLive) private var live

    /// Drawn dark by their publishers: shown light on the app's ground, as the released app does.
    private static let dark: Set<String> = ["cs2", "lol", "valorant"]

    var body: some View {
        ZStack {
            if let image {
                Image(decorative: image, scale: 1).renderingMode(plain || Self.dark.contains(title.id) ? .template : .original).resizable().aspectRatio(contentMode: .fit).transition(.opacity)
            } else if none { Image(systemName: "gamecontroller").font(.system(size: height * 0.62)).foregroundStyle(Theme.inkSubtle).transition(.opacity) }
        }
        .frame(width: width, height: height)
        .accessibilityHidden(true)
        .task(id: live ? title.logo : nil) {
            guard live else { image = nil; return }
            var got: CGImage?
            if let logo = title.logo { got = await ImageCache.shared.image(logo, pixels: ImageCache.bucket(max(width * 2, 240))) }
            guard !Task.isCancelled else { return }
            let cut = got.map(Self.trimmed)
            withAnimation(Motion.quick) { image = cut; none = cut == nil }
        }
    }

    static func trimmed(_ i: CGImage) -> CGImage {
        let w = i.width, h = i.height
        var alpha = [UInt8](repeating: 0, count: w * h * 4)
        guard w > 0, h > 0, let c = CGContext(data: &alpha, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return i }
        c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        var left = w, right = -1, top = h, bottom = -1
        for y in 0..<h { for x in 0..<w where alpha[(y * w + x) * 4 + 3] > 16 { left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y) } }
        guard right >= left else { return i }
        return i.cropping(to: CGRect(x: left, y: top, width: right - left + 1, height: bottom - top + 1)) ?? i
    }
}
