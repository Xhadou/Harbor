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
