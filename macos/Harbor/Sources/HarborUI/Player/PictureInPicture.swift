import AppKit
import HarborKit
import HarborPlayer
import SwiftUI

/// The film in a small window over everything (pip.rs, pip_window.rs, pip-chrome.tsx). "Detached"
/// leaves Harbor there to browse; "resize", the usual way, puts Harbor away until the film is back.
/// Only the picture moves: mpv plays on as it is.
@MainActor
@Observable
final class PictureInPicture {
    private(set) var on = false
    private(set) var controls = false
    let captions = SubtitleWindow()
    @ObservationIgnored private weak var model: PlayerModel?
    @ObservationIgnored private var panel: PipPanel?
    @ObservationIgnored private var resting: Task<Void, Never>?
    /// Where the viewer put it last, while Harbor runs.
    private static var kept: NSRect?

    init(model: PlayerModel) { self.model = model }

    /// The keyboard is on the small window.
    var hasKeys: Bool { panel?.isKeyWindow == true }
    private var reduceMotion: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    private var detached: Bool { model?.appModel?.settings?["pipBehavior"]?.string == "native" }

    func enter() {
        guard !on, let model, !model.awaitingFrame, let window = PlayerModel.window else { return }
        if window.styleMask.contains(.fullScreen) {
            // A full-screen window can't be put aside; the film leaves once it is an ordinary one again.
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: NSWindow.didExitFullScreenNotification) { break }
                self?.enter()
            }
            window.toggleFullScreen(nil)
            return
        }
        on = true
        let s = model.state
        let shape = CGFloat(s.sourceWidth ?? 16) / CGFloat(max(s.sourceHeight ?? 9, 1))
        let start = Self.fitted(shape, in: window.convertToScreen(window.contentLayoutRect.union(window.contentView?.bounds ?? .zero)))
        let panel = PipPanel(contentRect: start, shape: shape)
        self.panel = panel
        let content = PipContent()
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor.black.cgColor
        content.layer?.cornerRadius = 12
        content.layer?.masksToBounds = true
        content.moved = { [weak self] in self?.activity() }
        content.left = { [weak self] in self?.rest(after: 0.2) }
        panel.contentView = content
        model.player.showVideo(in: content)
        let chrome = NSHostingView(rootView: PipControls(pip: self, model: model))
        chrome.frame = content.bounds
        chrome.autoresizingMask = [.width, .height]
        content.addSubview(chrome)
        panel.setFrame(start, display: true)
        panel.orderFrontRegardless()
        model.tools.closePanel()
        model.controlsShown = false
        if model.appModel?.settings?["subShowInPip"]?.bool == false { model.player.set("sub-visibility", "no") }
        if detached {
            withAnimation(Motion.pick(.easeOut(duration: 0.3), reduce: reduceMotion)) { model.appModel?.playingAside = true }
            WindowButtons.show(true)
        } else {
            fade(window, to: 0) { window.orderOut(nil) }
        }
        move(panel, to: Self.kept ?? Self.corner(shape, on: window.screen))
        activity()
    }

    /// The film goes back into Harbor.
    func leave() {
        guard on, let model, let panel else { return }
        on = false
        captions.close()
        resting?.cancel()
        controls = false
        Self.kept = panel.frame
        guard let window = PlayerModel.window else { return finish() }
        if window.isMiniaturized { window.deminiaturize(nil) }
        if !detached || !window.isVisible { window.alphaValue = 0; window.orderFront(nil); fade(window, to: 1) {} }
        let shape = panel.frame.width / max(panel.frame.height, 1)
        move(panel, to: Self.fitted(shape, in: window.convertToScreen(window.contentView?.bounds ?? .zero))) { [weak self] in
            // The player is there again behind the picture before the picture goes into it.
            model.appModel?.playingAside = false
            Task {
                try? await Task.sleep(for: .milliseconds(60))
                window.makeKeyAndOrderFront(nil)
                NSApp.activate()
                panel.orderFrontRegardless()
                self?.finish()
                model.activity()
            }
        }
    }

    private func finish() {
        model?.player.set("sub-visibility", "yes")
        model?.player.returnVideo()
        panel?.orderOut(nil)
        panel = nil
    }

    /// Playback ended or was closed from the small window: Harbor comes back without it.
    func end() {
        resting?.cancel()
        guard let panel else { return }
        on = false
        captions.close()
        Self.kept = panel.frame
        self.panel = nil
        model?.appModel?.playingAside = false
        fade(panel, to: 0) { panel.orderOut(nil) }
        if let window = PlayerModel.window, !window.isVisible { window.alphaValue = 0; window.makeKeyAndOrderFront(nil); fade(window, to: 1) {} }
    }

    func toggleCaptions() { if let model { captions.toggle(model, beside: panel) } }

    // MARK: The controls over it

    func activity() {
        if !controls { withAnimation(.easeOut(duration: 0.15)) { controls = true } }
        rest(after: 2)
    }

    private func rest(after seconds: Double) {
        resting?.cancel()
        resting = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.model?.state.paused == false else { return }
            withAnimation(.easeOut(duration: 0.3)) { self.controls = false }
        }
    }

    // MARK: Moving

    private func move(_ panel: NSWindow, to frame: NSRect, then: (@MainActor () -> Void)? = nil) {
        guard !reduceMotion else {
            panel.setFrame(frame, display: true)
            then?()
            return
        }
        NSAnimationContext.runAnimationGroup { c in
            c.duration = 0.42
            c.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.2, 1)
            panel.animator().setFrame(frame, display: true)
        } completionHandler: { MainActor.assumeIsolated { then?() } }
    }

    private func fade(_ window: NSWindow, to alpha: CGFloat, then: @escaping @MainActor () -> Void) {
        NSAnimationContext.runAnimationGroup { c in
            c.duration = reduceMotion ? 0.12 : 0.28
            window.animator().alphaValue = alpha
        } completionHandler: { MainActor.assumeIsolated { then() } }
    }

    private static func corner(_ shape: CGFloat, on screen: NSScreen?) -> NSRect {
        let v = (screen ?? NSScreen.main)?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        let width: CGFloat = 480, height = width / shape
        return NSRect(x: v.maxX - width - 24, y: v.minY + 24, width: width, height: height)
    }

    private static func fitted(_ shape: CGFloat, in r: NSRect) -> NSRect {
        let width = min(r.width, r.height * shape), height = width / shape
        return NSRect(x: r.midX - width / 2, y: r.midY - height / 2, width: width, height: height)
    }
}

extension PlayerModel {
    func togglePictureInPicture() { if pip.on { pip.leave() } else if !cast.onScreen { pip.enter() } }
}

/// Above every window and on every desktop; moved by its picture, resized in the film's shape.
private final class PipPanel: NSPanel {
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
        title = tr("Picture-in-picture")
        animationBehavior = .none
    }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private final class PipContent: NSView {
    var moved: () -> Void = {}
    var left: () -> Void = {}
    override var mouseDownCanMoveWindow: Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseMoved(with event: NSEvent) { moved() }
    override func mouseEntered(with event: NSEvent) { moved() }
    override func mouseExited(with event: NSEvent) { left() }
}

/// The small window's controls, there while the pointer is.
private struct PipControls: View {
    let pip: PictureInPicture
    let model: PlayerModel
    private var state: PlayerState { model.state }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                button("xmark", 12, tr("Close player")) { model.close() }
                VStack(alignment: .leading, spacing: 1) {
                    Text(model.request.title.name).font(.system(size: 12, weight: .semibold))
                    if let v = model.request.episode { Text(tr("S{s} E{e}", ["s": v.season, "e": v.episode]) + " · \(v.label)").font(.system(size: 10.5)).foregroundStyle(.white.opacity(0.75)) }
                }
                .lineLimit(1)
                Spacer(minLength: 8)
                button(pip.captions.on ? "captions.bubble.fill" : "captions.bubble", 13, pip.captions.on ? tr("Hide subtitles window") : tr("Pop out subtitles")) { pip.toggleCaptions() }
                Button { pip.leave() } label: {
                    Label(tr("Exit PiP"), systemImage: "pip.exit").font(.system(size: 11, weight: .semibold)).padding(.horizontal, 10).frame(height: 26)
                        .background(Capsule().fill(.white.opacity(0.18))).contentShape(Capsule())
                }
                .buttonStyle(.plain).help(tr("Return to full window")).fixedSize()
            }
            .padding(10)
            .background(LinearGradient(colors: [.black.opacity(0.7), .clear], startPoint: .top, endPoint: .bottom).padding(.bottom, -20))
            Spacer(minLength: 0)
            VStack(spacing: 2) {
                if !model.request.isLive { PipSeekBar(model: model) }
                HStack(spacing: 6) {
                    HStack(spacing: 0) { button(VolumeControl.icon(state), 13, state.muted ? tr("Unmute") : tr("Mute")) { model.setMuted(!state.muted) } }.frame(maxWidth: .infinity, alignment: .leading)
                    if model.canStep(-1) || model.canStep(1) { button("backward.end.fill", 13, model.live == nil ? tr("Previous episode") : tr("Channel up"), on: model.canStep(-1)) { model.step(-1) } }
                    if !model.request.isLive { button("gobackward", 16, tr("Back {n}s", ["n": Int(model.seekBack)])) { model.seek(by: -model.seekBack) } }
                    button(state.paused ? "play.fill" : "pause.fill", 22, state.paused ? tr("Play") : tr("Pause")) { model.togglePause(); pip.activity() }
                    if !model.request.isLive { button("goforward", 16, tr("Forward {n}s", ["n": Int(model.seekForward)])) { model.seek(by: model.seekForward) } }
                    if model.canStep(-1) || model.canStep(1) { button("forward.end.fill", 13, model.live == nil ? tr("Next episode") : tr("Channel down"), on: model.canStep(1)) { model.step(1) } }
                    Text(model.request.isLive ? "" : clockText(state.position)).font(.system(size: 11, weight: .medium).monospacedDigit()).foregroundStyle(.white.opacity(0.85)).frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
            .padding(.horizontal, 12).padding(.bottom, 8)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.75)], startPoint: .top, endPoint: .bottom).padding(.top, -24))
        }
        .foregroundStyle(.white)
        .environment(\.layoutDirection, .leftToRight)
        .opacity(pip.controls ? 1 : 0)
        .allowsHitTesting(pip.controls)
        .contentShape(Rectangle())
        .preferredColorScheme(.dark)
        #if HARBOR_DRIVE
        .onReceive(NotificationCenter.default.publisher(for: DevDrive.moved)) { _ in pip.activity() }
        #endif
    }

    private func button(_ icon: String, _ size: CGFloat, _ label: String, on: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: icon).font(.system(size: size, weight: .semibold)).contentTransition(.symbolEffect(.replace)) }
            .buttonStyle(BarButton(size: 30)).disabled(!on).opacity(on ? 1 : 0.35).help(label).accessibilityLabel(label)
    }
}

private struct PipSeekBar: View {
    let model: PlayerModel
    var body: some View {
        let d = model.state.duration ?? 0
        GeometryReader { g in
            let w = g.size.width
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white).frame(width: d > 0 ? w * min(1, (model.scrubbing ?? model.state.position) / d) : 0)
            }
            .frame(height: 4).frame(maxHeight: .infinity).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in model.scrubbing = min(max(v.location.x / w, 0), 1) * d; model.pip.activity() }
                .onEnded { v in
                    if d > 0 { model.go(to: min(max(v.location.x / w, 0), 1) * d) }
                    Task { try? await Task.sleep(for: .milliseconds(250)); model.scrubbing = nil }
                })
        }
        .frame(height: 14)
    }
}
