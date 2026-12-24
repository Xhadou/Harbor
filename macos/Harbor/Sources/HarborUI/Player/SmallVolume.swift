import HarborKit
import HarborPlayer
import SwiftUI

/// Mute, and beside it a short slider with its number while the pointer is on either: for a film in a
/// small place (pip-volume.tsx). The wheel turns it by the player's own steps, past 100 % too.
struct SmallVolume: View {
    let model: PlayerModel
    var used: () -> Void = {}
    /// Over the button, where there is no room beside it.
    var above = false
    @State private var near = false
    @State private var inside = false
    @State private var dragging = false
    @State private var boosted = false
    @State private var leaving: Task<Void, Never>?
    private var state: PlayerState { model.state }

    var body: some View {
        let shown = near || dragging
        HStack(spacing: 2) {
            Button { used(); model.setMuted(!state.muted) } label: { Image(systemName: VolumeControl.icon(state)).font(.system(size: 13, weight: .semibold)).contentTransition(.symbolEffect(.replace)) }
                .buttonStyle(BarButton(size: 28)).help(state.muted ? tr("Unmute") : tr("Mute")).accessibilityLabel(state.muted ? tr("Unmute") : tr("Mute"))
                .overlay(alignment: .bottomLeading) {
                    if shown, above {
                        slider.padding(.horizontal, 12).darkGlass(in: .capsule).fixedSize()
                            // The gap under it counts as being on it.
                            .padding(.bottom, 8).contentShape(Rectangle())
                            .background(WheelPlace(model: model, used: turned, over: hovered))
                            .offset(y: -42).transition(.opacity.combined(with: .offset(y: 5)))
                    }
                }
            if shown, !above { slider.transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .leading))) }
        }
        .contentShape(Rectangle())
        .background(WheelPlace(model: model, used: turned, over: hovered))
    }

    /// It stays a moment after the pointer has gone, for the way from the button to the slider.
    private func hovered(_ on: Bool) {
        inside = on
        near(on)
    }

    /// The number shows with the wheel also where the controls came up under a resting pointer.
    private func turned() {
        used()
        near(true)
        if !inside { near(false) }
    }

    private func near(_ on: Bool) {
        leaving?.cancel()
        if on { withAnimation(Motion.quick) { near = true } } else {
            leaving = Task {
                try? await Task.sleep(for: .milliseconds(800))
                if !Task.isCancelled { withAnimation(Motion.quick) { near = false } }
            }
        }
    }

    private static let track: CGFloat = 64

    private var slider: some View {
        let most = model.kid ? 100 : model.extras.volumeMax, now = state.muted ? 0 : state.volume, track = Self.track
        let scale = VolumeScale(most: most, boosted: dragging ? boosted : now > 100.1)
        let at = track * scale.share(now), usual = track * VolumeScale.ordinary, past = scale.boosted && now > 100.1
        let color = past ? VolumeControl.boost(now, most: most) : .white
        return HStack(spacing: 6) {
            ZStack(alignment: .leading) {
                Capsule().fill(.white.opacity(0.25))
                Capsule().fill(.white).frame(width: past ? usual : at)
                if past { Capsule().fill(color).frame(width: at - usual).offset(x: usual) }
            }
            .frame(width: track, height: 4)
            .overlay(alignment: .leading) { Circle().fill(color).frame(width: 11, height: 11).offset(x: at - 5.5) }
            .frame(height: 24).contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    if !dragging { dragging = true; boosted = now > 100.1 }
                    used()
                    model.setVolume(VolumeScale(most: most, boosted: boosted).percent(at: v.location.x / track))
                }
                .onEnded { _ in dragging = false })
            Text("\(Int(now.rounded()))%").font(.system(size: 10.5, weight: .semibold).monospacedDigit()).foregroundStyle(color).frame(width: 32, alignment: .trailing)
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityElement()
        .accessibilityLabel(tr("Volume"))
        .accessibilityValue("\(Int(now.rounded()))%")
        .accessibilityAdjustableAction { model.volume(by: $0 == .increment ? 5 : -5) }
    }
}

/// Takes the wheel over what it lies behind, and says when the pointer is there: also in a window without the
/// keyboard, of an app that isn't in front.
private struct WheelPlace: NSViewRepresentable {
    let model: PlayerModel
    let used: () -> Void
    let over: (Bool) -> Void

    func makeNSView(context: Context) -> Spot { let v = Spot(); updateNSView(v, context: context); return v }
    func updateNSView(_ v: Spot, context: Context) { v.model = model; v.used = used; v.over = over }
    static func dismantleNSView(_ v: Spot, coordinator: ()) { v.stop() }

    final class Spot: NSView {
        weak var model: PlayerModel?
        var used: () -> Void = {}
        var over: (Bool) -> Void = { _ in }
        private var monitor: Any?
        private var wheel = WheelVolume()

        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            trackingAreas.forEach(removeTrackingArea)
            addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        }
        override func mouseEntered(with event: NSEvent) { over(true) }
        override func mouseExited(with event: NSEvent) { over(false) }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            stop()
            guard window != nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .scrollWheel) { [weak self] e in
                nonisolated(unsafe) let e = e
                return MainActor.assumeIsolated { self?.take(e) ?? false } ? nil : e
            }
        }

        func stop() { if let monitor { NSEvent.removeMonitor(monitor) }; monitor = nil }

        private func take(_ e: NSEvent) -> Bool {
            guard e.window === window, let model, e.modifierFlags.isDisjoint(with: [.command, .control]), bounds.insetBy(dx: -4, dy: -6).contains(convert(e.locationInWindow, from: nil)) else { return false }
            if let to = wheel.next(e, model) { model.setVolume(to * 100) }
            used()
            return true
        }
    }
}
