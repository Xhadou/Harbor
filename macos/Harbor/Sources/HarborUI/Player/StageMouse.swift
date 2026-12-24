import AppKit
import HarborKit
import SwiftUI

/// The mouse on the picture itself (drag-click-stage.tsx, use-hold-speed.ts): a click plays or
/// pauses, two are full screen, a held button plays faster until it is let go, and dragging moves
/// the window.
@MainActor
final class StageMouse {
    /// A click waits this long for a second one: two are one gesture, and must not pause the film on the way.
    private static let clickWait = 0.22

    private var down: (at: Date, from: CGPoint)?
    private var taken = false
    private var holding: Task<Void, Never>?
    private var waiting: Task<Void, Never>?
    private var acted = false
    private var lastClick = (at: Date.distantPast, place: CGPoint.zero)

    func moved(_ v: DragGesture.Value, _ model: PlayerModel) {
        guard let down else {
            down = (v.time, v.startLocation)
            taken = false
            guard model.takesHold else { return }
            holding = Task { [weak self, weak model] in
                try? await Task.sleep(for: .milliseconds(350))
                guard !Task.isCancelled, let self, let model, model.takesHold else { return }
                self.taken = model.hold(true)
            }
            return
        }
        guard !taken, v.time.timeIntervalSince(down.at) >= 0.15, max(abs(v.translation.width), abs(v.translation.height)) > 8 else { return }
        taken = true
        holding?.cancel()
        guard model.takesHold, !PlayerModel.isFullScreen, let window = PlayerModel.window,
              let e = NSApp.currentEvent, e.type == .leftMouseDragged || e.type == .leftMouseDown else { return }
        window.performDrag(with: e)
        // The window's own drag keeps the release to itself; what was pressed here still has to hear of it.
        if let up = NSEvent.mouseEvent(with: .leftMouseUp, location: e.locationInWindow, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 0) {
            window.postEvent(up, atStart: false)
        }
    }

    func released(_ v: DragGesture.Value, _ model: PlayerModel) {
        let was = taken || down == nil
        gone(model)
        if !was, max(abs(v.translation.width), abs(v.translation.height)) <= 8 { click(v.location, model) }
    }

    /// The press is over, however it ended: a film must never be left running fast.
    func gone(_ model: PlayerModel) {
        holding?.cancel()
        holding = nil
        if taken { model.hold(false) }
        down = nil
        taken = false
    }

    private func click(_ place: CGPoint, _ model: PlayerModel) {
        let now = Date()
        let second = now.timeIntervalSince(lastClick.at) < NSEvent.doubleClickInterval && hypot(place.x - lastClick.place.x, place.y - lastClick.place.y) < 8
        lastClick = second ? (.distantPast, .zero) : (now, place)
        model.activity()
        guard model.tools.clear else {
            if !model.tools.editing { _ = model.tools.closeTop() }
            return
        }
        guard second else {
            acted = false
            waiting?.cancel()
            waiting = Task { [weak self, weak model] in
                try? await Task.sleep(for: .seconds(Self.clickWait))
                guard !Task.isCancelled, let self, let model else { return }
                self.waiting = nil
                self.acted = true
                self.press(model)
            }
            return
        }
        // The first click had already paused: that is taken back.
        if let waiting { waiting.cancel(); self.waiting = nil } else if acted { press(model) }
        acted = false
        PlayerModel.window?.toggleFullScreen(nil)
    }

    private func press(_ model: PlayerModel) {
        let resuming = model.resting
        model.togglePause()
        if resuming { model.controlsGoSoon() }
    }
}

extension View {
    /// Everything of the player that is not a control of its own is the picture.
    func stageMouse(_ model: PlayerModel, on: Bool = true) -> some View { modifier(StageMousePlace(model: model, on: on)) }
}

private struct StageMousePlace: ViewModifier {
    let model: PlayerModel
    let on: Bool
    @State private var mouse = StageMouse()
    @GestureState private var pressed = false

    func body(content: Content) -> some View {
        content
            .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .updating($pressed) { _, on, _ in on = true }
                .onChanged { mouse.moved($0, model) }
                .onEnded { mouse.released($0, model) }, including: on ? .all : .subviews)
            // Something else took the press over.
            .onChange(of: pressed) { _, on in if !on { mouse.gone(model) } }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in mouse.gone(model) }
            .onDisappear { mouse.gone(model) }
            .dropDestination(for: URL.self) { files, _ in
                guard !model.kid, let file = files.first(where: { $0.isFileURL && isSubtitleFile($0.lastPathComponent) }) else { return false }
                model.load(subtitle: file, dropped: true)
                return true
            }
    }
}
