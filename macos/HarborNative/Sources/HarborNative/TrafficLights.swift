import AppKit

/// Moves the traffic lights in from the corner, and keeps them there.
///
/// This is the only code that places them. The windowing library can do it too
/// (`trafficLightPosition` in the Tauri config), but it repeats its move on every
/// redraw, full screen included, and works the place out from the main window's
/// height. In full screen the lights live in a separate 32 pt title bar window,
/// so that move put them about 900 pt above it: no lights, no way out of full
/// screen with the mouse. Full screen is left to AppKit here.
///
/// The system also lays the title bar out again on its own (a resize, leaving
/// full screen, the sharing badge when the window is recorded), which returns the
/// lights to the corner. This watches the lights and moves them back.
@MainActor
final class TrafficLights {
    static let x: CGFloat = 22
    static let y: CGFloat = 32
    /// A layout that keeps undoing the move must not turn into a loop.
    private static let mostPerSecond = 6

    private weak var window: NSWindow?
    private var observers: [NSObjectProtocol] = []
    private var pending = false
    private var retryPending = false
    private var recent: [Date] = []

    init(window: NSWindow) {
        self.window = window
        guard let close = window.standardWindowButton(.closeButton),
            let container = close.superview?.superview
        else { return }
        let center = NotificationCenter.default
        for view in [close, container] {
            view.postsFrameChangedNotifications = true
            observers.append(
                center.addObserver(
                    forName: NSView.frameDidChangeNotification, object: view, queue: .main
                ) { [weak self] _ in
                    MainActor.assumeIsolated { self?.schedule() }
                })
        }
        for name in [
            NSWindow.didResizeNotification, NSWindow.didEndLiveResizeNotification,
            NSWindow.didExitFullScreenNotification,
        ] {
            observers.append(
                center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.schedule() }
                })
        }
        restore()
    }

    /// After the layout that moved them has finished, not inside it.
    private func schedule() {
        guard !pending else { return }
        pending = true
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.pending = false
                self?.restore()
            }
        }
    }

    /// Whether the lights are somewhere other than where they belong.
    var isDisplaced: Bool {
        guard let window, let close = window.standardWindowButton(.closeButton),
            let container = close.superview?.superview
        else { return false }
        return abs(close.frame.origin.x - Self.x) > 0.5
            || abs(container.frame.height - (close.frame.height + Self.y)) > 0.5
    }

    func restore() {
        guard let window, !window.styleMask.contains(.fullScreen), isDisplaced,
            let close = window.standardWindowButton(.closeButton),
            let miniaturize = window.standardWindowButton(.miniaturizeButton),
            let zoom = window.standardWindowButton(.zoomButton),
            let container = close.superview?.superview
        else { return }
        let now = Date()
        recent = recent.filter { now.timeIntervalSince($0) < 1 }
        guard recent.count < Self.mostPerSecond else {
            // Held back, not dropped: once the layout settles they still go back.
            retryLater()
            return
        }
        recent.append(now)

        let height = close.frame.height + Self.y
        var frame = container.frame
        frame.size.height = height
        frame.origin.y = window.frame.height - height
        container.frame = frame
        let spacing = miniaturize.frame.origin.x - close.frame.origin.x
        for (index, button) in [close, miniaturize, zoom].enumerated() {
            button.setFrameOrigin(
                NSPoint(x: Self.x + CGFloat(index) * spacing, y: button.frame.origin.y))
        }
    }

    private func retryLater() {
        guard !retryPending else { return }
        retryPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in
            MainActor.assumeIsolated {
                self?.retryPending = false
                self?.restore()
            }
        }
    }
}
