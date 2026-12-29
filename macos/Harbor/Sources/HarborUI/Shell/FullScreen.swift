import AppKit
import HarborKit
import Observation

/// Full screen as Settings › Playback › On screen wants it: the Mac's own, or the window as large as the screen
/// has room for, and where the window goes afterwards.
@MainActor
@Observable
final class FullScreen {
    static let shared = FullScreen()
    @ObservationIgnored weak var app: AppModel?
    /// Where the window stood before it was made as large as it goes.
    private(set) var before: NSRect?
    @ObservationIgnored private var watching: NSObjectProtocol?

    private var window: NSWindow? { PlayerModel.window }
    private var kind: FullScreenKind { FullScreenKind(setting: app?.setting("fullscreenMode")?.string) }
    var isReal: Bool { window?.styleMask.contains(.fullScreen) == true }
    var isOn: Bool { isReal || before != nil && window.map { w in w.screen.map { WindowRules.fills(w.frame, $0.visibleFrame) } ?? false } == true }

    func watch(_ app: AppModel) {
        self.app = app
        guard watching == nil else { return }
        watching = NotificationCenter.default.addObserver(forName: NSWindow.didExitFullScreenNotification, object: nil, queue: .main) { [weak self] n in
            let w = n.object as? NSWindow
            MainActor.assumeIsolated { if let self, let w, w === self.window { self.settle(w) } }
        }
    }

    func toggle() {
        guard let w = window else { return }
        if isReal { return w.toggleFullScreen(nil) }
        if isOn { return shrink(w) }
        guard kind == .filled, let free = w.screen?.visibleFrame else { return w.toggleFullScreen(nil) }
        before = w.frame
        move(w, free)
    }

    /// The player went: the window with it, where it isn't to stay.
    func playerClosed() {
        guard app?.flag("keepFullscreenOnExit") == false, isOn else { return }
        toggle()
    }

    private func shrink(_ w: NSWindow) {
        guard let old = before else { return }
        before = nil
        move(w, place(old, w))
    }

    private func settle(_ w: NSWindow) {
        guard app?.flag("fullscreenRestorePosition") == false else { return }
        move(w, place(w.frame, w))
    }

    private func place(_ old: NSRect, _ w: NSWindow) -> NSRect {
        guard app?.flag("fullscreenRestorePosition") == false, let free = w.screen?.visibleFrame else { return old }
        return WindowRules.centred(old.size, in: free)
    }

    private func move(_ w: NSWindow, _ to: NSRect) {
        w.setFrame(to, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
}
