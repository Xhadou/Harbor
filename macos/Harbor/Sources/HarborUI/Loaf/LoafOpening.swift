import QuartzCore
import SwiftUI

// The loader opens into the film: the bar runs out to both sides as a line of light, parts, and takes the two halves
// of the page along (docs/identity/v2/app.html).

enum LoafOpening {
    static let length = 1.65
    /// The line at the edge of each half.
    static let thin: CGFloat = 1
    /// The line is on its way out before it parts.
    fileprivate static let line = 0.42, parts = 0.2

    /// Slow to let go, quick through the middle, soft at the end.
    fileprivate static func glide(_ t: Double) -> Double { t < 0.42 ? 0.42 * pow(t / 0.42, 2.6) : 1 - 0.58 * pow((1 - t) / 0.58, 2.6) }
}

/// One half of the page. The window server moves it out of the window, down for a positive `away`.
struct LoafHalf<Content: View>: NSViewRepresentable {
    let away: CGFloat
    let opens: CFTimeInterval?
    @ViewBuilder let content: Content

    func makeNSView(context: Context) -> Host { Host(rootView: AnyView(EmptyView())) }
    func updateNSView(_ v: Host, context: Context) {
        v.rootView = AnyView(content.frame(maxWidth: .infinity, maxHeight: .infinity).environment(\.self, context.environment))
        v.set(opens, away)
    }

    final class Host: NSHostingView<AnyView> {
        private var opens: CFTimeInterval?

        required init(rootView: AnyView) {
            super.init(rootView: rootView)
            wantsLayer = true
            // The cat hangs over the edge.
            clipsToBounds = false
            safeAreaRegions = []
            sizingOptions = []
        }

        required init?(coder: NSCoder) { nil }

        func set(_ opens: CFTimeInterval?, _ away: CGFloat) {
            guard opens != self.opens, let layer else { return }
            self.opens = opens
            guard let opens else { layer.removeAnimation(forKey: "away"); return }
            let a = CAKeyframeAnimation(keyPath: "transform.translation.y"), down = superview?.isFlipped == false ? -away : away
            a.values = (0...80).map { down * LoafOpening.glide(Double($0) / 80) }
            a.beginTime = layer.convertTime(opens + LoafOpening.parts, from: nil)
            a.duration = LoafOpening.length - LoafOpening.parts
            a.fillMode = .both
            a.isRemovedOnCompletion = false
            layer.add(a, forKey: "away")
        }
    }
}

/// The edge of a half: nothing until the film comes, then a white line that runs from the bar out to both sides.
struct LoafEdge: NSViewRepresentable {
    let bar: CGFloat
    let opens: CFTimeInterval?

    func makeNSView(context: Context) -> Line { Line() }
    func updateNSView(_ v: Line, context: Context) { v.set(opens, from: bar) }

    final class Line: NSView {
        private let light = CALayer()
        private var opens: CFTimeInterval?

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            light.backgroundColor = CGColor(gray: 1, alpha: 1)
            light.opacity = 0
            layer?.addSublayer(light)
        }

        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            light.frame = bounds
            CATransaction.commit()
        }

        func set(_ opens: CFTimeInterval?, from bar: CGFloat) {
            guard opens != self.opens else { return }
            self.opens = opens
            guard let opens, bounds.width > 0 else { light.removeAllAnimations(); return }
            let wide = CABasicAnimation(keyPath: "transform.scale.x")
            wide.fromValue = bar / bounds.width
            wide.toValue = 1
            wide.duration = LoafOpening.line
            wide.timingFunction = CAMediaTimingFunction(controlPoints: 0.65, 0, 0.35, 1)
            let seen = CAKeyframeAnimation(keyPath: "opacity")
            seen.values = [0, 1, 1, 0.25]
            seen.keyTimes = [0, 0.08, 0.35, 0.75]
            seen.duration = LoafOpening.length
            for a in [wide, seen] {
                a.beginTime = light.convertTime(opens, from: nil)
                a.fillMode = .both
                a.isRemovedOnCompletion = false
            }
            light.add(wide, forKey: "wide")
            light.add(seen, forKey: "seen")
        }
    }
}
