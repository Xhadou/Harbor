import QuartzCore
import SwiftUI

// What moves while a film is on its way. The window server moves it by itself: the app is at its busiest just
// then, and whatever it drew frame by frame would stutter.

/// Back and forth for ever, on one clock: a page that comes over another carries on where that one is.
private func swing(_ keyPath: String, from: Any, to: Any, seconds: Double, in layer: CALayer) -> CABasicAnimation {
    let a = CABasicAnimation(keyPath: keyPath), whole = seconds * 2, now = CACurrentMediaTime()
    a.fromValue = from
    a.toValue = to
    a.duration = seconds
    a.autoreverses = true
    a.repeatCount = .infinity
    a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
    a.beginTime = layer.convertTime((now / whole).rounded(.down) * whole, from: nil)
    return a
}

/// A breath in and out while something is on its way. It takes all the room it is given.
struct Breathing<Content: View>: NSViewRepresentable {
    let on: Bool
    @ViewBuilder let content: Content

    func makeNSView(context: Context) -> Chest { Chest(rootView: AnyView(content.frame(maxWidth: .infinity, maxHeight: .infinity))) }
    func updateNSView(_ v: Chest, context: Context) {
        v.rootView = AnyView(content.frame(maxWidth: .infinity, maxHeight: .infinity).environment(\.self, context.environment))
        v.set(on)
    }

    final class Chest: NSHostingView<AnyView> {
        private var on = false

        required init(rootView: AnyView) {
            super.init(rootView: rootView)
            wantsLayer = true
            layer?.masksToBounds = false
            safeAreaRegions = []
            sizingOptions = []
        }

        required init?(coder: NSCoder) { nil }

        func set(_ on: Bool) { if on != self.on { self.on = on; go() } }
        /// Out of the window its animations are dropped.
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); go() }

        private func go() {
            guard let layer else { return }
            guard on, window != nil else {
                guard layer.animation(forKey: "breath") != nil else { return }
                let back = CABasicAnimation(keyPath: "opacity")
                back.fromValue = layer.presentation()?.opacity ?? 1
                back.duration = 0.3
                layer.removeAnimation(forKey: "breath")
                layer.add(back, forKey: "back")
                return
            }
            guard layer.animation(forKey: "breath") == nil else { return }
            layer.add(swing("opacity", from: 1.0, to: 0.55, seconds: 1.3, in: layer), forKey: "breath")
        }
    }
}

/// The part of the bar that runs where there is nothing to count.
struct RunningPart: NSViewRepresentable {
    let on: Bool

    func makeNSView(context: Context) -> Track { Track() }
    func updateNSView(_ v: Track, context: Context) { v.set(on) }

    final class Track: NSView {
        private let part = CALayer()
        private var on = false, width: CGFloat = 0

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            part.backgroundColor = CGColor(gray: 1, alpha: 0.75)
            layer?.addSublayer(part)
        }

        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); go() }

        override func layout() {
            super.layout()
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            part.frame = CGRect(x: 0, y: 0, width: bounds.width * 0.3, height: bounds.height)
            part.cornerRadius = bounds.height / 2
            CATransaction.commit()
            go()
        }

        func set(_ on: Bool) { self.on = on; go() }

        private func go() {
            guard on, window != nil, bounds.width > 0 else { part.removeAnimation(forKey: "run"); return }
            guard part.animation(forKey: "run") == nil || width != bounds.width else { return }
            width = bounds.width
            part.add(swing("transform.translation.x", from: 0, to: bounds.width * 0.7, seconds: 1.1, in: part), forKey: "run")
        }
    }
}
