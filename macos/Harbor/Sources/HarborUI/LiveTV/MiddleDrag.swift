import AppKit
import SwiftUI

/// Dragging with the middle button (use-middle-drag-pan.ts): tells how far it went since the last time.
struct MiddleDrag: NSViewRepresentable {
    let moved: (CGSize) -> Void

    func makeNSView(context: Context) -> Pad { Pad() }
    func updateNSView(_ v: Pad, context: Context) { v.moved = moved }
    static func dismantleNSView(_ v: Pad, coordinator: ()) { v.stop() }

    final class Pad: NSView {
        var moved: (CGSize) -> Void = { _ in }
        private var monitor: Any?
        private var dragging = false

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: [.otherMouseDown, .otherMouseDragged, .otherMouseUp]) { [weak self] e in
                MainActor.assumeIsolated { self?.take(e) ?? false } ? nil : e
            }
        }

        private func take(_ e: NSEvent) -> Bool {
            switch e.type {
            case .otherMouseDown:
                guard e.buttonNumber == 2, e.window === window, bounds.contains(convert(e.locationInWindow, from: nil)) else { return false }
                dragging = true
                NSCursor.closedHand.push()
            case .otherMouseDragged:
                guard dragging else { return false }
                moved(CGSize(width: e.deltaX, height: e.deltaY))
            default:
                guard dragging else { return false }
                end()
            }
            return true
        }

        private func end() { if dragging { dragging = false; NSCursor.pop() } }

        func stop() {
            end()
            if let monitor { NSEvent.removeMonitor(monitor) }
            monitor = nil
        }
    }
}
