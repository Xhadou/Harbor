import AppKit

/// Reports how much of the top of the screen the title bar covers in full screen.
///
/// In full screen the traffic lights live in a separate 32 pt title bar window that
/// AppKit slides in over the content when the pointer reaches the top edge, and out
/// again when it leaves. Nothing in the window moves for it, so the page's own top
/// controls (the player's Back and title) end up under it. The page moves them down
/// by the reported height instead (`--mac-fullscreen-bar`).
///
/// The bar's container sits one bar height above the top while hidden and at 0 while
/// shown (measured on macOS 27 with a standalone window), and its window posts a
/// move for every step of the slide; either change triggers a reading.
@MainActor
final class FullScreenBar {
    /// About as long as AppKit's own slide of the bar.
    static let slideDuration: TimeInterval = 0.25

    private weak var window: NSWindow?
    private let report: (Double) -> Void
    private var observers: [NSObjectProtocol] = []
    private var watchedBarWindow: NSWindow?
    private var reported: Double = 0

    init(window: NSWindow, report: @escaping (Double) -> Void) {
        self.window = window
        self.report = report
        let center = NotificationCenter.default
        observers.append(
            center.addObserver(
                forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.watchBar() }
            })
        observers.append(
            center.addObserver(
                forName: NSWindow.willExitFullScreenNotification, object: window, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.stopWatching() }
            })
        if let close = window.standardWindowButton(.closeButton),
            let container = close.superview?.superview
        {
            container.postsFrameChangedNotifications = true
            observers.append(
                center.addObserver(
                    forName: NSView.frameDidChangeNotification, object: container, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.poke() }
                })
        }
    }

    /// The bar window exists only in full screen, so it is looked up on each entry.
    private func watchBar() {
        guard let bar = window?.standardWindowButton(.closeButton)?.window,
            bar !== window, bar !== watchedBarWindow
        else {
            read()
            return
        }
        watchedBarWindow = bar
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSWindow.didMoveNotification, object: bar, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.poke() }
            })
        read()
    }

    /// Reads now, and again once the slide (about a quarter of a second) is over: the
    /// last move of a slide can come before the bar's fade has finished.
    private func poke() {
        read()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            MainActor.assumeIsolated { self?.read() }
        }
    }

    private func stopWatching() {
        send(0)
    }

    private func read() {
        guard let window, window.styleMask.contains(.fullScreen),
            let close = window.standardWindowButton(.closeButton),
            let bar = close.window, bar !== window,
            let container = close.superview?.superview
        else {
            send(0)
            return
        }
        let height = container.frame.height
        let shown = bar.alphaValue > 0.01 && container.frame.minY > -height / 2
        send(shown ? Double(height) : 0)
    }

    private func send(_ height: Double) {
        guard height != reported else { return }
        reported = height
        report(height)
    }
}
