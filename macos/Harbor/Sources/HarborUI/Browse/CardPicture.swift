import AppKit
import SwiftUI

/// A card's picture, filling its frame. It fades in like `RemoteImage` does, but the window server
/// runs the fade: one of SwiftUI's own redraws the words of every card beside it on each frame of
/// it, and a row's worth of posters arriving during a scroll then costs more than a frame.
struct CardPicture: View {
    let url: String?
    let pixels: Int
    /// Which part stays when the picture is taller than its frame.
    var anchor: Anchor = .center
    @State private var loaded: Loaded?
    @Environment(\.artLive) private var live

    enum Anchor { case center, top }

    /// Held for as long as it is shown: the memory cache may drop it at any time.
    private struct Loaded { let url: String; let image: CGImage; let fetched: Bool }

    init(_ url: String?, width: CGFloat, height: CGFloat, anchor: Anchor = .center) {
        self.url = url
        pixels = ImageCache.bucket(max(width, height) * 2)
        self.anchor = anchor
    }

    var body: some View {
        let ready = !live ? nil : loaded?.image ?? url.flatMap { ImageCache.shared.cached($0, pixels: pixels) }
        PictureLayer(image: ready, fades: loaded?.fetched == true, anchor: anchor)
            .accessibilityHidden(true)
            .task(id: live ? url : nil) {
                guard live else { loaded = nil; return }
                guard let url, loaded?.url != url else { return }
                if let here = ImageCache.shared.cached(url, pixels: pixels) {
                    loaded = Loaded(url: url, image: here, fetched: false)
                    return
                }
                guard let image = await ImageCache.shared.image(url, pixels: pixels), !Task.isCancelled else { return }
                loaded = Loaded(url: url, image: image, fetched: true)
            }
    }
}

private struct PictureLayer: NSViewRepresentable {
    let image: CGImage?
    let fades: Bool
    let anchor: CardPicture.Anchor

    func makeNSView(context: Context) -> PictureView { PictureView() }
    func updateNSView(_ view: PictureView, context: Context) { view.show(image, fades: fades, anchor: anchor) }
}

private final class PictureView: NSView {
    private let picture = CALayer()
    private var image: CGImage?
    private var anchor = CardPicture.Anchor.center

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .never
        // Nothing but the fade below moves by itself.
        picture.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull(), "contentsRect": NSNull()]
        layer?.addSublayer(picture)
    }

    required init?(coder: NSCoder) { fatalError("not from a nib") }

    /// The card around it takes the pointer.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func layout() {
        super.layout()
        picture.frame = bounds
        crop()
    }

    func show(_ new: CGImage?, fades: Bool, anchor: CardPicture.Anchor) {
        guard new !== image || anchor != self.anchor else { return }
        let first = image == nil
        image = new
        self.anchor = anchor
        crop()
        picture.contents = new
        guard first, fades, new != nil else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.25
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        picture.add(fade, forKey: "fade")
    }

    /// The part of the picture that fills the frame at its own proportions.
    private func crop() {
        guard let image, bounds.width > 0, bounds.height > 0 else { return }
        let ours = bounds.width / bounds.height, its = CGFloat(image.width) / CGFloat(max(image.height, 1))
        // From the top of the picture: the layer's own origin is at its bottom.
        picture.contentsRect = its > ours
            ? CGRect(x: (1 - ours / its) / 2, y: 0, width: ours / its, height: 1)
            : CGRect(x: 0, y: anchor == .top ? 1 - its / ours : (1 - its / ours) / 2, width: 1, height: its / ours)
    }
}
