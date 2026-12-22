import AppKit
import SwiftUI

extension View {
    /// A sidebar row whose selection stays grey when the list has the keyboard, not the system's blue.
    func quietSelection() -> some View { background { QuietRow() } }
}

private struct QuietRow: NSViewRepresentable {
    func makeNSView(context: Context) -> RowFinder { RowFinder() }
    func updateNSView(_ view: RowFinder, context: Context) {}

    final class RowFinder: NSView {
        private var watch: NSKeyValueObservation?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            watch = nil
            guard window != nil else { return }
            var v = superview
            while let up = v, !(up is NSTableRowView) { v = up.superview }
            guard let row = v as? NSTableRowView else { return }
            // The list says "emphasized" on every change of focus; there is no style to ask for instead.
            watch = row.observe(\.isEmphasized, options: [.initial, .new]) { row, _ in
                MainActor.assumeIsolated { if row.isEmphasized { row.isEmphasized = false } }
            }
        }

        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}
