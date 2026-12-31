import HarborKit
import QuartzCore
import SwiftUI

/// The cat, lying on the lower edge of its place (500 by 220).
struct LoafCat: NSViewRepresentable {
    static let shape = LoafDrawing.stage.width / LoafDrawing.stage.height

    let coat: LoafCoat
    let moves: Bool
    /// When the film came: from then on it rides up with the upper half.
    var opens: CFTimeInterval?

    func makeNSView(context: Context) -> Place { Place(coat: coat) }
    func updateNSView(_ v: Place, context: Context) { v.actor.update(coat: coat, act: opens.map { .riding($0) } ?? (moves ? .loafing : .still)) }
    static func dismantleNSView(_ v: Place, coordinator: ()) { v.actor.update(coat: v.actor.coat, act: .still) }

    final class Place: NSView {
        let actor: LoafActor

        init(coat: LoafCoat) {
            actor = LoafActor(coat: coat)
            super.init(frame: .zero)
            wantsLayer = true
            clipsToBounds = false
            layer?.addSublayer(actor.figure.layer)
        }

        required init?(coder: NSCoder) { nil }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func layout() { super.layout(); fit() }
        override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); fit() }
        private func fit() { actor.figure.fit(bounds.size, up: true, scale: window?.backingScaleFactor ?? 2) }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); actor.seen(window != nil) }
    }
}
