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
    /// Takes the picture at whatever size it is in memory: for one that must be there at once.
    var atOnce = false
    /// Says there is no picture when its address leads to none, instead of staying empty.
    var says = false
    @State private var loaded: Loaded?
    @State private var missing: String?
    @Environment(\.artLive) private var live
    @Environment(\.cardLook) private var look

    enum Anchor {
        case center
        /// Where a portrait has the face: a little below its top.
        case face
    }

    /// Held for as long as it is shown: the memory cache may drop it at any time.
    private struct Loaded { let url: String; let image: ImageCache.Surface; let fetched: Bool }

    init(_ url: String?, width: CGFloat, height: CGFloat, anchor: Anchor = .center, atOnce: Bool = false, says: Bool = false) {
        self.says = says
        self.atOnce = atOnce
        self.url = url
        pixels = ImageCache.bucket(max(width, height) * 2)
        self.anchor = anchor
    }

    private func here(_ url: String) -> ImageCache.Surface? {
        atOnce ? ImageCache.shared.nearestSurface(url, pixels: pixels) : ImageCache.shared.cachedSurface(url, pixels: pixels)
    }

    var body: some View {
        let ready = !live ? nil : loaded?.image ?? url.flatMap { here($0) }
        PictureLayer(image: ready, arrives: loaded?.fetched == true ? look.arrives : .off, anchor: anchor)
            .overlay { if says, ready == nil, let url, missing == url { NoPicture(lit: false).transition(.opacity) } }
            .accessibilityHidden(true)
            .task(id: live ? url : nil) {
                guard live else { loaded = nil; return }
                guard let url, loaded?.url != url else { return }
                if let here = here(url) {
                    loaded = Loaded(url: url, image: here, fetched: false)
                    return
                }
                let image = await ImageCache.shared.surface(url, pixels: pixels)
                guard !Task.isCancelled else { return }
                guard let image else {
                    if says { withAnimation(Motion.quick) { missing = url } }
                    return
                }
                loaded = Loaded(url: url, image: image, fetched: true)
            }
    }
}

private struct PictureLayer: NSViewRepresentable {
    let image: ImageCache.Surface?
    let arrives: ArrivalEffect
    let anchor: CardPicture.Anchor

    func makeNSView(context: Context) -> PictureView { PictureView() }
    func updateNSView(_ view: PictureView, context: Context) { view.show(image, arrives: arrives, anchor: anchor) }
}

private final class PictureView: NSView {
    private let picture = CALayer()
    private var image: ImageCache.Surface?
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

    func show(_ new: ImageCache.Surface?, arrives: ArrivalEffect, anchor: CardPicture.Anchor) {
        guard new !== image || anchor != self.anchor else { return }
        let first = image == nil
        image = new
        self.anchor = anchor
        crop()
        picture.contents = new?.contents
        guard first, arrives != .off, let new else { return }
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 0
        fade.toValue = 1
        fade.duration = 0.25
        fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
        picture.add(fade, forKey: "fade")
        if arrives == .blur { sharpen(new) }
    }

    /// The picture comes out of a small copy of itself: a filter over every card would cost each frame its share.
    private func sharpen(_ new: ImageCache.Surface) {
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        Task { [weak self] in
            guard let soft = await Self.soft(new), let self, image === new else { return }
            let over = CALayer()
            over.contents = soft
            over.contentsRect = picture.contentsRect
            over.frame = bounds
            over.magnificationFilter = .linear
            over.opacity = 0
            layer?.addSublayer(over)
            let clear = CABasicAnimation(keyPath: "opacity")
            clear.fromValue = 1
            clear.toValue = 0
            clear.duration = 0.45
            clear.timingFunction = CAMediaTimingFunction(name: .easeOut)
            CATransaction.begin()
            CATransaction.setCompletionBlock { over.removeFromSuperlayer() }
            over.add(clear, forKey: "clear")
            CATransaction.commit()
        }
    }

    private nonisolated static func soft(_ s: ImageCache.Surface) async -> CGImage? {
        let small = CGSize(width: 14, height: max(1, 14 * CGFloat(s.height) / CGFloat(max(s.width, 1))))
        let image = CIImage(ioSurface: s.contents)
        let scaled = image.transformed(by: CGAffineTransform(scaleX: small.width / image.extent.width, y: small.height / image.extent.height))
        return softener.createCGImage(scaled, from: CGRect(origin: .zero, size: small))
    }
    nonisolated private static let softener = CIContext(options: [.cacheIntermediates: false])

    /// The part of the picture that fills the frame at its own proportions.
    private func crop() {
        guard let image, bounds.width > 0, bounds.height > 0 else { return }
        let ours = bounds.width / bounds.height, its = CGFloat(image.width) / CGFloat(max(image.height, 1))
        // From the top of the picture: the layer's own origin is at its bottom.
        picture.contentsRect = its > ours
            ? CGRect(x: (1 - ours / its) / 2, y: 0, width: ours / its, height: 1)
            : CGRect(x: 0, y: (1 - its / ours) * (anchor == .face ? 0.8 : 0.5), width: 1, height: its / ours)
    }
}
