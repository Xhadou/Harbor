import QuartzCore
import SwiftUI

/// The part of the bar that runs where there is nothing to count.
struct RunningPart: NSViewRepresentable {
    let on: Bool

    func makeNSView(context: Context) -> Track { Track() }
    func updateNSView(_ v: Track, context: Context) { v.part.set(on) }

    final class Track: NSView {
        let part = RunningLight()

        init() {
            super.init(frame: .zero)
            wantsLayer = true
            layer?.addSublayer(part.layer)
        }

        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); part.seen(window != nil) }
        override func layout() { super.layout(); part.fit(bounds.size) }
    }
}
