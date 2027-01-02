import AppKit
import SwiftUI

/// Looks after the window around the pages: where its three buttons are, and what of it the title
/// bar of full screen covers.
struct WindowFit: NSViewRepresentable {
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ view: Probe, context: Context) {}

    final class Probe: NSView {
        private var lights: TrafficLights?
        private var bar: FullScreenBar?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, lights == nil else { return }
            lights = TrafficLights(window: window)
            InterfaceScale.shared.changed = { [weak self] in self?.lights?.restore() }
            bar = FullScreenBar(window: window) { Chrome.shared.set(bar: $0) }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
}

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
    /// Their centre, from the window's top.
    static let center: CGFloat = 30
    /// A layout that keeps undoing the move must not turn into a loop.
    private static let mostPerSecond = 6

    private weak var window: NSWindow?
    private var observers: [NSObjectProtocol] = []
    private var pending = false
    private var retryPending = false
    private var recent: [Date] = []
    /// Whether an edge of the window is being dragged; a test says so itself.
    var dragged: () -> Bool = { false }
    private var moving = false

    init(window: NSWindow) {
        self.window = window
        dragged = { [weak window] in window?.inLiveResize == true }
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

    /// After the layout that moved them has finished, not inside it. While an edge is dragged, at
    /// once: every step moves them, and a step late they are seen jumping.
    private func schedule() {
        if dragged() { return restore() }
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
        return abs(close.frame.origin.x - Self.x * k) > 0.5
            || abs(close.frame.origin.y - Self.bottom(close, k)) > 0.5
            || abs(container.frame.height - (close.frame.height + Self.y * k)) > 0.5
    }

    /// Their height in a title bar of ours. The system, laying a bar this tall out itself, puts them at its top.
    private static func bottom(_ button: NSButton, _ k: CGFloat) -> CGFloat { button.frame.height / 2 + (y - center) * k }

    /// They stand in the middle of the pages' own first line, at whatever scale that is drawn.
    private var k: CGFloat { Chrome.shared.scale }

    func restore() {
        guard !moving, let window, !window.styleMask.contains(.fullScreen), isDisplaced,
            let close = window.standardWindowButton(.closeButton),
            let miniaturize = window.standardWindowButton(.miniaturizeButton),
            let zoom = window.standardWindowButton(.zoomButton),
            let container = close.superview?.superview
        else { return }
        // A drag moves them many times a second, once for each of its steps: no loop to hold back.
        if !dragged() {
            let now = Date()
            recent = recent.filter { now.timeIntervalSince($0) < 1 }
            guard recent.count < Self.mostPerSecond else {
                // Held back, not dropped: once the layout settles they still go back.
                retryLater()
                return
            }
            recent.append(now)
        }
        moving = true
        defer { moving = false }

        let height = close.frame.height + Self.y * k
        var frame = container.frame
        frame.size.height = height
        frame.origin.y = window.frame.height - height
        container.frame = frame
        let spacing = miniaturize.frame.origin.x - close.frame.origin.x
        for (index, button) in [close, miniaturize, zoom].enumerated() {
            button.setFrameOrigin(
                NSPoint(x: Self.x * k + CGFloat(index) * spacing, y: Self.bottom(button, k)))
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
    private weak var window: NSWindow?
    private let report: (CGFloat) -> Void
    private var observers: [NSObjectProtocol] = []
    private var watchedBarWindow: NSWindow?
    private var reported: CGFloat = 0

    init(window: NSWindow, report: @escaping (CGFloat) -> Void) {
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
        send(shown ? height : 0)
    }

    private func send(_ height: CGFloat) {
        guard height != reported else { return }
        reported = height
        report(height)
    }
}

/// Bare glass that moves the window as its title bar does: dragged, or double-clicked for what
/// System Settings says that does.
struct WindowDrag: NSViewRepresentable {
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ view: Handle, context: Context) {}

    final class Handle: NSView {
        override func mouseDown(with event: NSEvent) {
            guard let window else { return }
            guard event.clickCount == 2 else { return window.performDrag(with: event) }
            switch UserDefaults.standard.string(forKey: "AppleActionOnDoubleClick") {
            case "Minimize": window.miniaturize(nil)
            case "None": break
            default: window.zoom(nil)
            }
        }
    }
}
