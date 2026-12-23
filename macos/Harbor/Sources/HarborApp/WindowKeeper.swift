import AppKit
import HarborUI

/// Stands before SwiftUI's own delegate of the main window, to answer one question itself: closed while a film
/// plays, the window goes out of sight with the film paused in it, instead of being taken down.
@MainActor final class WindowKeeper: NSObject, NSWindowDelegate {
    private weak var model: AppModel?
    private weak var window: NSWindow?
    // Asked for by AppKit's message sending, on the main thread like the rest.
    private nonisolated(unsafe) weak var real: (any NSWindowDelegate)?
    private var leaving = false

    func keep(_ w: NSWindow, _ model: AppModel?) {
        self.model = model
        guard w.delegate !== self else { return }
        real = w.delegate
        window = w
        w.delegate = self
    }

    func windowShouldClose(_ w: NSWindow) -> Bool {
        guard model?.windowPutAway() == true else { return real?.windowShouldClose?(w) ?? true }
        // Out of sight in a space of its own, a window leaves that space empty.
        if w.styleMask.contains(.fullScreen) {
            leaving = true
            w.toggleFullScreen(nil)
        } else { w.orderOut(nil) }
        return false
    }

    func windowDidExitFullScreen(_ note: Notification) {
        real?.windowDidExitFullScreen?(note)
        guard leaving else { return }
        leaving = false
        window?.orderOut(nil)
    }

    override nonisolated func responds(to s: Selector!) -> Bool { super.responds(to: s) || real?.responds(to: s) == true }
    override nonisolated func forwardingTarget(for s: Selector!) -> Any? { real?.responds(to: s) == true ? real : super.forwardingTarget(for: s) }
}
