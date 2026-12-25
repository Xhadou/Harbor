import HarborKit
import SwiftUI

/// A picture from the web that fills its place, over the page's grey until it is there. Decoded at the size it is
/// shown at, off the main thread (ImageCache); one that is in memory is there in the first frame.
struct Art: View {
    let url: String?
    /// Asked for where the first leads to nothing.
    var or: String?
    /// The longer side it is shown at, in points.
    let side: CGFloat
    /// The part that stays where the picture is taller or wider than its place.
    var keeps = Alignment.center
    /// In the picture's place where there is none.
    var without: String?
    @Environment(\.displayScale) private var scale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var got: Got?
    @State private var missing = false

    private struct Got { let url: String; let image: CGImage }
    private var pixels: Int { Self.pixels(side, scale) }
    /// What a picture of this size is kept as: asked for ahead at another one, it would be decoded twice.
    static func pixels(_ side: CGFloat, _ scale: CGFloat) -> Int { ImageCache.bucket(min(side * scale, 1920)) }
    private var here: CGImage? {
        if let got, got.url == url || got.url == or { return got.image }
        return [url, or].lazy.compactMap { $0 }.compactMap { ImageCache.shared.cached($0, pixels: pixels) }.first
    }

    var body: some View {
        Theme.surface
            .overlay(alignment: keeps) {
                if let here { Image(decorative: here, scale: 1).resizable().scaledToFill().transition(.opacity) }
                else if missing || url == nil, let without {
                    Text(without).font(.footnote.weight(.semibold)).foregroundStyle(Theme.inkMuted).multilineTextAlignment(.center).minimumScaleFactor(0.7).padding(10)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).transition(.opacity)
                }
            }
            .clipped()
            .accessibilityHidden(true)
            .task(id: url) { await fetch() }
    }

    private func fetch() async {
        guard let url, got == nil || got?.url != url && got?.url != or else { return }
        missing = false
        for address in [url, or].compactMap({ $0 }) {
            // It may have come between drawing and asking, and the cache may let go of it later: held here, it is drawn and stays.
            if let image = ImageCache.shared.cached(address, pixels: pixels) { got = Got(url: address, image: image); return }
            let image = await ImageCache.shared.image(address, pixels: pixels)
            guard !Task.isCancelled else { return }
            if image == nil, address == url { Portraits.shared.gone(address) }
            if let image { return withAnimation(Motion.pick(.easeOut(duration: 0.25), reduce: reduceMotion)) { got = Got(url: address, image: image) } }
        }
        withAnimation(Motion.quick) { missing = true }
    }
}

/// A title in its own lettering, or in type where it has none. Black lettering is drawn white: the page is dark.
struct TitleMark: View {
    let name: String
    let logo: String?
    var width: CGFloat = 260
    var height: CGFloat = 92
    var font = Font.largeTitle.bold()
    var side = Alignment.bottom
    @Environment(\.displayScale) private var scale
    @State private var got: Got?
    /// The lettering that couldn't be had.
    @State private var none: String?

    private struct Got { let name: String; let logo: String; let image: CGImage }

    init(_ t: TitleRef, logo: String? = nil, width: CGFloat = 260, height: CGFloat = 92, font: Font = .largeTitle.bold(), side: Alignment = .bottom) {
        name = t.name; self.logo = logo ?? t.logoArt; self.width = width; self.height = height; self.font = font; self.side = side
    }

    private var pixels: Int { ImageCache.bucket(width * scale) }

    var body: some View {
        // A better one of the same title takes the place of the one that is there, once it has come.
        let here = got.flatMap { $0.name == name ? $0 : nil } ?? logo.flatMap { l in ImageCache.shared.cached(l, pixels: pixels).map { Got(name: name, logo: l, image: $0) } }
        ZStack(alignment: side) {
            if let here {
                Image(decorative: here.image, scale: 1).resizable().renderingMode(LogoTone.isBlack(here.image, at: here.logo) ? .template : .original)
                    .scaledToFit().foregroundStyle(Theme.ink).shadow(color: .black.opacity(0.35), radius: 10, y: 3).transition(.opacity)
            } else if logo == nil || none == logo {
                Text(name).font(font).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.6).foregroundStyle(Theme.ink)
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 3).transition(.opacity)
            }
        }
        .frame(maxWidth: width).frame(height: height, alignment: side)
        .accessibilityElement(children: .ignore).accessibilityLabel(name).accessibilityAddTraits(.isHeader)
        .task(id: [name, logo]) {
            guard let logo, got?.name != name || got?.logo != logo else { return }
            let name = name
            if let image = ImageCache.shared.cached(logo, pixels: pixels) { got = Got(name: name, logo: logo, image: image); return }
            let image = await ImageCache.shared.image(logo, pixels: pixels)
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { if let image { got = Got(name: name, logo: logo, image: image) } else { none = logo } }
        }
    }
}
