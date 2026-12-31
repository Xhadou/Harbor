import HarborKit
import ImageIO
import SwiftUI

/// A remote picture filling its frame. One already in memory shows at once; one that has to load
/// fades in over `placeholder`.
public struct RemoteImage: View {
    let url: String?
    let pixels: Int
    var contentMode: ContentMode = .fill
    /// Takes the picture at whatever size it is in memory: for one that must be there at once.
    var atOnce = false
    /// Read again when it is asked for larger than it was: for one that follows the window's size.
    var sharpens = false
    /// Told once a picture is there.
    var arrived: (() -> Void)?
    @State private var loaded: Loaded?

    /// Held by the view for as long as it is shown: the memory cache may drop it at any time.
    private struct Loaded {
        let url: String
        let image: CGImage
        let fetched: Bool
        let pixels: Int
    }
    private struct Wanted: Equatable { var url: String?; var pixels: Int }
    @Environment(\.displayScale) private var scale
    @Environment(\.artLive) private var live

    /// `width` and `height` in points: the picture is decoded for the larger side at this screen's scale.
    public init(_ url: String?, width: CGFloat, height: CGFloat, contentMode: ContentMode = .fill, atOnce: Bool = false, sharpens: Bool = false, arrived: (() -> Void)? = nil) {
        self.url = url
        self.arrived = arrived
        pixels = ImageCache.bucket(max(width, height) * 2)
        self.contentMode = contentMode
        self.atOnce = atOnce
        self.sharpens = sharpens
    }

    public var body: some View {
        let ready = !live ? nil : loaded?.image ?? url.flatMap { atOnce ? ImageCache.shared.nearest($0, pixels: pixels) : ImageCache.shared.cached($0, pixels: pixels) }
        ZStack {
            if let ready {
                Image(decorative: ready, scale: 1)
                    .resizable()
                    .aspectRatio(contentMode: contentMode)
                    // Fades in only when it had to be fetched; a picture already here is just there.
                    .transition(loaded?.fetched != true ? .identity : .opacity.animation(.easeOut(duration: 0.25)))
            }
        }
        .task(id: Wanted(url: live ? url : nil, pixels: sharpens ? pixels : 0)) {
            guard live else { loaded = nil; return }
            guard let url else { return }
            let sharper = loaded?.url == url
            if let loaded, sharper, !sharpens || loaded.pixels >= pixels { return }
            if let here = atOnce ? ImageCache.shared.nearest(url, pixels: pixels) : ImageCache.shared.cached(url, pixels: pixels) {
                loaded = Loaded(url: url, image: here, fetched: false, pixels: pixels)
                if !sharper { arrived?() }
                return
            }
            // A window being dragged larger asks at every step: only where it comes to rest is read.
            if sharper { guard (try? await Task.sleep(for: .milliseconds(200))) != nil else { return } }
            // The old picture stays until the new one is here.
            guard let image = await ImageCache.shared.image(url, pixels: pixels), !Task.isCancelled else { return }
            loaded = Loaded(url: url, image: image, fetched: true, pixels: pixels)
            if !sharper { arrived?() }
        }
    }
}

extension EnvironmentValues {
    /// False far from what is on screen: pictures there are let go of until they are near again.
    @Entry var artLive = true
}
