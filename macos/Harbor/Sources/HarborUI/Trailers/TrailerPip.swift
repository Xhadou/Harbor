import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

/// The trailer in a small window over everything (native-trailer-player.tsx togglePiP). Only the
/// picture moves; the trailer's screen waits behind it, and closing that closes the small one.
@MainActor
@Observable
final class TrailerPip {
    private(set) var on = false
    private(set) var controls = false
    /// Where the picture stands on the screen, in its window.
    @ObservationIgnored var place = CGRect.zero
    @ObservationIgnored private var panel: TrailerPanel?
    @ObservationIgnored private var flight: FilmFlight?
    @ObservationIgnored private weak var player: Player?
    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var resting: Task<Void, Never>?
    private static var kept: NSRect?
    /// Its corners on the trailer's screen.
    static let corner: CGFloat = 22
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// `press` plays, rests or starts it again; `exit` is asked for from the small window.
    func enter(_ player: Player, name: String, press: @escaping () -> Void) {
        guard !on, panel == nil, let window = NSApp.keyWindow ?? NSApp.mainWindow, let content = window.contentView else { return }
        self.player = player
        self.window = window
        let s = player.state, shape = CGFloat(s.sourceWidth ?? 16) / CGFloat(max(s.sourceHeight ?? 9, 1))
        let start = here(shape) ?? window.frame
        let panel = TrailerPanel(contentRect: start, shape: shape)
        self.panel = panel
        let view = TrailerPanelView()
        view.moved = { [weak self] in self?.activity() }
        view.left = { [weak self] in self?.rest(after: 0.2) }
        view.key = { [weak self] in self?.key($0, press) ?? false }
        let chrome = NSHostingView(rootView: TrailerPipControls(pip: self, state: player.state, name: name, press: press))
        let flight = FilmFlight(panel, content: view, chrome: chrome, shape: shape, corner: Self.corner * Chrome.shared.scale)
        self.flight = flight
        // Clicked, it takes the keys: space, P and Escape.
        panel.makeFirstResponder(view)
        panel.setFrame(start, display: true)
        let left = player.handVideo(to: flight.film)
        panel.orderFrontRegardless()
        on = true
        let v = (window.screen ?? NSScreen.main)?.visibleFrame ?? content.bounds, width: CGFloat = 420
        let there = Self.kept ?? NSRect(x: v.maxX - width - 24, y: v.minY + 24, width: width, height: width / shape)
        Task { [self] in
            try? await Task.sleep(for: .milliseconds(34))
            left?.removeFromSuperview()
            if on { flight.fly(to: there) { [weak self] in self?.activity() } }
        }
    }

    func leave() {
        guard on, let panel, let flight else { return }
        withAnimation(Motion.quick) { on = false; controls = false }
        resting?.cancel()
        Self.kept = flight.place
        window?.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        flight.fly(to: here(flight.place.width / max(flight.place.height, 1)) ?? flight.place, page: Self.corner * Chrome.shared.scale) { [weak self] in
            _ = self?.player?.returnVideo()
            self?.panel = nil; self?.flight = nil
            Task {
                try? await Task.sleep(for: .milliseconds(50))
                panel.orderOut(nil)
            }
        }
    }

    /// The trailer's screen goes: so does this.
    func end() {
        resting?.cancel()
        on = false
        guard let panel else { return }
        Self.kept = flight?.place ?? panel.frame
        self.panel = nil; flight = nil
        NSAnimationContext.runAnimationGroup { c in
            c.duration = reduceMotion ? 0.12 : 0.28
            panel.animator().alphaValue = 0
        } completionHandler: { MainActor.assumeIsolated { panel.orderOut(nil) } }
    }

    private func here(_ shape: CGFloat) -> NSRect? {
        guard let window, let v = window.contentView, place.width > 0 else { return nil }
        let place = place.applying(.init(scaleX: Chrome.shared.scale, y: Chrome.shared.scale))
        let flipped = NSRect(x: place.minX, y: v.bounds.height - place.maxY, width: place.width, height: place.height)
        let r = window.convertToScreen(v.convert(v.isFlipped ? place : flipped, to: nil)), width = min(r.width, r.height * shape)
        return NSRect(x: r.midX - width / 2, y: r.midY - width / shape / 2, width: width, height: width / shape)
    }

    private func key(_ e: NSEvent, _ press: () -> Void) -> Bool {
        switch e.charactersIgnoringModifiers?.lowercased() {
        case " ": press()
        case "p", "\u{1b}": leave()
        default: return false
        }
        return true
    }

    func activity() {
        if !controls { withAnimation(.easeOut(duration: 0.15)) { controls = true } }
        rest(after: 2)
    }

    private func rest(after seconds: Double) {
        resting?.cancel()
        resting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, player?.state.paused == false else { return }
            withAnimation(.easeOut(duration: 0.3)) { self.controls = false }
        }
    }
}

private final class TrailerPanel: NSPanel {
    init(contentRect: NSRect, shape: CGFloat) {
        super.init(contentRect: contentRect, styleMask: [.borderless, .resizable, .nonactivatingPanel], backing: .buffered, defer: false)
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        isMovableByWindowBackground = true
        isFloatingPanel = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        contentAspectRatio = NSSize(width: shape, height: 1)
        minSize = NSSize(width: 240, height: 240 / shape)
        title = tr("Picture in Picture")
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class TrailerPanelView: NSView {
    var moved: () -> Void = {}
    var left: () -> Void = {}
    var key: (NSEvent) -> Bool = { _ in false }
    override var mouseDownCanMoveWindow: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func keyDown(with event: NSEvent) { if !key(event) { super.keyDown(with: event) } }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { moved() }
    override func mouseEntered(with event: NSEvent) { moved() }
    override func mouseExited(with event: NSEvent) { left() }
}

private struct TrailerPipControls: View {
    let pip: TrailerPip
    let state: PlayerState
    let name: String
    let press: () -> Void

    var body: some View {
        VStack {
            HStack {
                Text(verbatim: name).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 8)
                button("pip.exit", 14, tr("Exit Picture in Picture")) { pip.leave() }
            }
            Spacer(minLength: 0)
            button(state.paused ? "play.fill" : "pause.fill", 22, state.paused ? tr("Play") : tr("Pause")) { press(); pip.activity() }
        }
        .padding(10)
        .background(LinearGradient(colors: [.black.opacity(0.6), .clear, .black.opacity(0.6)], startPoint: .top, endPoint: .bottom))
        .foregroundStyle(.white)
        .environment(\.layoutDirection, .leftToRight)
        .opacity(pip.controls ? 1 : 0).allowsHitTesting(pip.controls)
        .preferredColorScheme(.dark)
    }

    private func button(_ icon: String, _ size: CGFloat, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: size, weight: .semibold)).contentTransition(.symbolEffect(.replace)) }
            .buttonStyle(BarButton(size: 30)).help(label).accessibilityLabel(label)
    }
}
