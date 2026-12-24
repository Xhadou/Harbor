import HarborKit
import SwiftUI

/// An addon's picture (addon-logo.tsx): its own, the app's of a well-known one, or its letter on a colour
/// that is always the same for it.
struct AddonFace: View {
    var id = ""
    let name: String
    let logo: String?
    var size: CGFloat = 56
    @State private var found: Found?
    @Environment(\.artLive) private var live

    private struct Found: Equatable {
        let pictures: [String]
        let image: CGImage?
        let fetched: Bool
    }

    private static func packed(_ file: String) -> String? { Bundle.main.url(forResource: file, withExtension: "png", subdirectory: "addon-logos")?.absoluteString }

    private var pixels: Int { ImageCache.bucket(size * 2) }
    private func fits(_ i: CGImage) -> Bool { AddonLooks.fits(width: i.width, height: i.height, size: size) }

    /// What can be drawn in this very frame; nil while a picture has to be fetched first.
    private func here(_ pictures: [String]) -> Found? {
        if let found, found.pictures == pictures { return found }
        for p in pictures {
            guard let i = ImageCache.shared.cached(p, pixels: pixels) else { return nil }
            if fits(i) { return Found(pictures: pictures, image: i, fetched: false) }
        }
        return Found(pictures: pictures, image: nil, fetched: false)
    }

    var body: some View {
        let pictures = AddonLooks.pictures(id: id, name: name, logo: logo, at: Self.packed), now = here(pictures)
        ZStack {
            if let image = now?.image {
                Theme.fillWell
                Image(decorative: image, scale: 1).resizable().aspectRatio(contentMode: .fit)
                    .transition(now?.fetched == true ? .opacity.animation(.easeOut(duration: 0.25)) : .identity)
            } else if now != nil { tile.transition(now?.fetched == true ? .opacity.animation(.easeOut(duration: 0.25)) : .identity) } else { Theme.elevated }
        }
        .frame(width: size, height: size)
        .clipShape(.rect(cornerRadius: max(4, size * 0.22), style: .continuous))
        .accessibilityHidden(true)
        .task(id: live ? pictures : []) {
            guard live, found?.pictures != pictures else { return }
            if let now = here(pictures) { return found = now }
            for p in pictures {
                let i = await ImageCache.shared.image(p, pixels: pixels)
                if Task.isCancelled { return }
                if let i, fits(i) { return found = Found(pictures: pictures, image: i, fetched: true) }
            }
            found = Found(pictures: pictures, image: nil, fetched: true)
        }
    }

    private var tile: some View {
        let c = AddonLooks.colours(id: id, name: name)
        return LinearGradient(colors: [Color(hex: c.from), Color(hex: c.to)], startPoint: .topLeading, endPoint: .bottomTrailing)
            .overlay { Text(verbatim: AddonLooks.letter(name)).font(.system(size: (size * 0.5).rounded(), weight: .bold)).foregroundStyle(.white.opacity(0.95)) }
    }
}
