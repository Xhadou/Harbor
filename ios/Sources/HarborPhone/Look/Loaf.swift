import CoreImage
import HarborKit
import SwiftUI

// The Mac's LoafCat, LoafOpening and LoaderMotion as the phone's views; what they do is shared (LoafMoves).

/// The cat, lying on the lower edge of its place (500 by 220).
struct LoafCat: UIViewRepresentable {
    static let shape = LoafDrawing.stage.width / LoafDrawing.stage.height

    let coat: LoafCoat
    let moves: Bool
    /// When the film came: from then on it rides up with the upper half.
    var opens: CFTimeInterval?

    func makeUIView(context: Context) -> Place { Place(coat: coat) }
    func updateUIView(_ v: Place, context: Context) { v.actor.update(coat: coat, act: opens.map { .riding($0) } ?? (moves ? .loafing : .still)) }
    static func dismantleUIView(_ v: Place, coordinator: ()) { v.actor.update(coat: v.actor.coat, act: .still) }

    final class Place: Moving {
        let actor: LoafActor

        init(coat: LoafCoat) {
            actor = LoafActor(coat: coat)
            super.init()
            layer.addSublayer(actor.figure.layer)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            actor.figure.fit(bounds.size, up: false, scale: traitCollection.displayScale)
        }
        override func seen(_ on: Bool) { actor.seen(on) }
    }
}

/// A view whose layers move by themselves. The phone drops their animations when the app is left, and they begin again with it.
class Moving: UIView {
    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        NotificationCenter.default.addObserver(self, selector: #selector(again), name: UIApplication.willEnterForegroundNotification, object: nil)
    }

    required init?(coder: NSCoder) { nil }
    override func didMoveToWindow() { super.didMoveToWindow(); seen(window != nil) }
    @objc private func again() { seen(window != nil) }
    func seen(_ on: Bool) {}
}

/// One half of the page. It leaves the screen, down for a positive `away`.
struct LoafHalf<Content: View>: UIViewControllerRepresentable {
    let away: CGFloat
    let opens: CFTimeInterval?
    @ViewBuilder let content: Content

    func makeUIViewController(context: Context) -> Host { Host(rootView: AnyView(EmptyView())) }
    func updateUIViewController(_ v: Host, context: Context) {
        v.rootView = AnyView(content.frame(maxWidth: .infinity, maxHeight: .infinity).environment(\.self, context.environment))
        v.set(opens, away)
    }

    final class Host: UIHostingController<AnyView> {
        private var opens: CFTimeInterval?

        override init(rootView: AnyView) {
            super.init(rootView: rootView)
            safeAreaRegions = []
            sizingOptions = []
            view.backgroundColor = .clear
            // The cat hangs over the edge.
            view.clipsToBounds = false
        }

        required init?(coder: NSCoder) { nil }

        func set(_ opens: CFTimeInterval?, _ away: CGFloat) {
            guard opens != self.opens else { return }
            self.opens = opens
            LoafOpening.part(view.layer, opens: opens, by: away)
        }
    }
}

/// The edge of a half: nothing until the film comes, then a white line that runs from the bar out to both sides.
struct LoafEdge: UIViewRepresentable {
    let bar: CGFloat
    let opens: CFTimeInterval?

    func makeUIView(context: Context) -> Line { Line() }
    func updateUIView(_ v: Line, context: Context) { v.set(opens, from: bar) }

    final class Line: Moving {
        private let light = CALayer()
        private var opens: CFTimeInterval?

        override init() {
            super.init()
            light.backgroundColor = CGColor(gray: 1, alpha: 1)
            light.opacity = 0
            layer.addSublayer(light)
        }

        required init?(coder: NSCoder) { nil }

        override func layoutSubviews() {
            super.layoutSubviews()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            // Not its frame, which the running line changes.
            light.bounds = CGRect(origin: .zero, size: bounds.size)
            light.position = CGPoint(x: bounds.midX, y: bounds.midY)
            CATransaction.commit()
        }

        func set(_ opens: CFTimeInterval?, from bar: CGFloat) {
            guard opens != self.opens else { return }
            self.opens = opens
            LoafOpening.light(light, opens: bounds.width > 0 ? opens : nil, share: bar / max(bounds.width, 1))
        }
    }
}

/// The bar the cat lies on. A phone's film comes from the web, where there is nothing to count: its light runs back and forth.
struct LoafBar: View {
    let runs: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Capsule().fill(.white.opacity(0.14))
            .overlay { Running(on: runs && !reduceMotion).opacity(runs ? 1 : 0) }
            .clipShape(.capsule)
    }

    private struct Running: UIViewRepresentable {
        let on: Bool
        func makeUIView(context: Context) -> Track { Track() }
        func updateUIView(_ v: Track, context: Context) { v.part.set(on) }

        final class Track: Moving {
            let part = RunningLight()
            override init() { super.init(); layer.addSublayer(part.layer) }
            required init?(coder: NSCoder) { nil }
            override func layoutSubviews() { super.layoutSubviews(); part.fit(bounds.size) }
            override func seen(_ on: Bool) { part.seen(on) }
        }
    }
}

/// A picture far out of focus. Worked out once and small: the two halves of the page that show it move over a film.
enum FarPicture {
    private final class Box: @unchecked Sendable { let image: CGImage; init(_ i: CGImage) { image = i } }
    // NSCache and CIContext are thread-safe.
    nonisolated(unsafe) private static let made: NSCache<NSString, Box> = { let c = NSCache<NSString, Box>(); c.countLimit = 6; return c }()
    nonisolated(unsafe) private static let context = CIContext(options: [.cacheIntermediates: false])

    static func cached(_ url: String?) -> CGImage? { url.flatMap { made.object(forKey: $0 as NSString)?.image } }

    @MainActor static func of(_ url: String, pixels: Int) async -> CGImage? {
        if let c = cached(url) { return c }
        guard let picture = await ImageCache.shared.image(url, pixels: pixels),
              let far = await Task.detached(priority: .userInitiated, operation: { make(picture) }).value else { return nil }
        made.setObject(Box(far), forKey: url as NSString)
        return far
    }

    nonisolated static func make(_ picture: CGImage) -> CGImage? {
        let from = CIImage(cgImage: picture), by = 480 / max(from.extent.width, 1), small = from.transformed(by: CGAffineTransform(scaleX: by, y: by)), room = small.extent.integral
        let far = small.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: [kCIInputRadiusKey: 11]).applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: 1.4])
        return context.createCGImage(far, from: room.insetBy(dx: 1, dy: 1))
    }
}
