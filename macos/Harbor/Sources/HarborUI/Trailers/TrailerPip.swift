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
    @ObservationIgnored private weak var player: Player?
    @ObservationIgnored private weak var window: NSWindow?
    @ObservationIgnored private var resting: Task<Void, Never>?
    private static var kept: NSRect?
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }

    /// `press` plays, rests or starts it again; `exit` is asked for from the small window.
    func enter(_ player: Player, name: String, press: @escaping () -> Void) {
        guard !on, let window = NSApp.keyWindow ?? NSApp.mainWindow, let content = window.contentView else { return }
        self.player = player
        self.window = window
        let s = player.state, shape = CGFloat(s.sourceWidth ?? 16) / CGFloat(max(s.sourceHeight ?? 9, 1))
        let start = here(shape) ?? window.frame
        let panel = TrailerPanel(contentRect: start, shape: shape)
        self.panel = panel
        let view = TrailerPanelView()
        view.wantsLayer = true
        view.layer?.backgroundColor = NSColor.black.cgColor
        view.layer?.cornerRadius = 12
        view.layer?.masksToBounds = true
        view.moved = { [weak self] in self?.activity() }
        view.left = { [weak self] in self?.rest(after: 0.2) }
        view.key = { [weak self] in self?.key($0, press) ?? false }
        panel.contentView = view
        player.showVideo(in: view)
        let chrome = NSHostingView(rootView: TrailerPipControls(pip: self, state: player.state, name: name, press: press))
        chrome.frame = view.bounds
        chrome.autoresizingMask = [.width, .height]
        view.addSubview(chrome)
        panel.setFrame(start, display: true)
        panel.orderFrontRegardless()
        withAnimation(Motion.quick) { on = true }
        let v = (window.screen ?? NSScreen.main)?.visibleFrame ?? content.bounds, width: CGFloat = 420
        move(panel, to: Self.kept ?? NSRect(x: v.maxX - width - 24, y: v.minY + 24, width: width, height: width / shape))
        activity()
    }

    func leave() {
        guard on, let panel else { return }
        withAnimation(Motion.quick) { on = false; controls = false }
        resting?.cancel()
        Self.kept = panel.frame
        window?.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        move(panel, to: here(panel.frame.width / max(panel.frame.height, 1)) ?? panel.frame) { [weak self] in
            self?.player?.returnVideo()
            panel.orderOut(nil)
            self?.panel = nil
        }
    }

    /// The trailer's screen goes: so does this.
    func end() {
        resting?.cancel()
        on = false
        guard let panel else { return }
        Self.kept = panel.frame
        self.panel = nil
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

    private func move(_ panel: NSWindow, to frame: NSRect, then: (@MainActor () -> Void)? = nil) {
        guard !reduceMotion else { panel.setFrame(frame, display: true); then?(); return }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.42
            c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.2, 1)
            panel.animator().setFrame(frame, display: true)
        } completionHandler: { MainActor.assumeIsolated { then?() } }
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
