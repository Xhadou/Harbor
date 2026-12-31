import QuartzCore
import SwiftUI

/// One half of the page. It leaves the window, down for a positive `away`.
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
            LoafOpening.part(layer, opens: opens, by: superview?.isFlipped == false ? -away : away)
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
            LoafOpening.light(light, opens: bounds.width > 0 ? opens : nil, share: bar / max(bounds.width, 1))
        }
    }
}
