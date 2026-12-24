import SwiftUI

/// The arrow keys on a page of all sorts of controls: each says where it stands, and a key goes to the
/// nearest one that way. Only the two spots a step touches are drawn again.
@MainActor
final class SpotKeys {
    @MainActor @Observable
    final class Light { fileprivate(set) var on = false }

    private struct Spot { var frame: CGRect; var press: () -> Void }
    private var spots: [String: Spot] = [:]
    private var lights: [String: Light] = [:]
    private(set) var lit: String?
    /// Told where the keys went, to scroll there.
    var moved: (String) -> Void = { _ in }

    func light(_ id: String) -> Light {
        if let l = lights[id] { return l }
        let l = Light()
        l.on = lit == id
        lights[id] = l
        return l
    }

    func set(_ id: String?) {
        guard id != lit else { return }
        lit.map { light($0).on = false }
        lit = id
        id.map { light($0).on = true }
    }

    fileprivate func place(_ id: String, _ frame: CGRect, _ press: @escaping () -> Void) { spots[id] = Spot(frame: frame, press: press) }
    fileprivate func drop(_ id: String) { spots[id] = nil }

    /// The keys, or the pointer, have been on a control of the page.
    private(set) var used = false
    /// The keys were on it last, not the pointer.
    private(set) var stepped = false
    /// Where the pointer rested at the last step: until it moves, what slides under it isn't pointed at.
    private var rested = NSEvent.mouseLocation

    /// A row the pointer is on is lit as if the keys were there: one light for both.
    func point(_ id: String) {
        guard id != lit, rested != NSEvent.mouseLocation else { return }
        (used, stepped) = (true, false)
        set(id)
    }

    func has(_ id: String) -> Bool { spots[id] != nil }

    /// False when nothing stands that way. `start`: where the keys begin.
    @discardableResult
    func move(dx: Int, dy: Int, start: String? = nil) -> Bool {
        guard let from = lit.flatMap({ spots[$0]?.frame }) else {
            let first = start.flatMap { has($0) ? $0 : nil } ?? spots.min { ($0.value.frame.minY, $0.value.frame.minX) < ($1.value.frame.minY, $1.value.frame.minX) }?.key
            guard let first else { return false }
            go(first)
            return true
        }
        guard let to = Self.nearest(spots.mapValues(\.frame).filter { $0.key != lit }, from: from, dx: dx, dy: dy) else { return false }
        go(to)
        return true
    }

    private func go(_ id: String) { (used, stepped, rested) = (true, true, NSEvent.mouseLocation); SoundDesk.shared.play(.step); set(id); moved(id) }

    /// The nearest that way: how far along counts once, how far aside counts more, unless they face each other.
    nonisolated static func nearest(_ spots: [String: CGRect], from f: CGRect, dx: Int, dy: Int) -> String? {
        func score(_ r: CGRect) -> CGFloat? {
            let along: CGFloat, aside: CGFloat, off: CGFloat
            if dy != 0 {
                along = dy > 0 ? r.minY - f.maxY : f.minY - r.maxY
                aside = max(0, max(r.minX - f.maxX, f.minX - r.maxX)); off = abs(r.minX - f.minX)
            } else {
                along = dx > 0 ? r.minX - f.maxX : f.minX - r.maxX
                aside = max(0, max(r.minY - f.maxY, f.minY - r.maxY)); off = abs(r.midY - f.midY)
                // Sideways stays in its line.
                if aside > 24 { return nil }
            }
            return along < -6 ? nil : max(along, 0) + aside * 3 + off * 0.05
        }
        return spots.compactMap { id, r in score(r).map { (id, $0) } }.min { ($0.1, $0.0) < ($1.1, $1.0) }?.0
    }

    /// Presses the lit one; false when none is.
    func press() -> Bool {
        guard let spot = lit.flatMap({ spots[$0] }) else { return false }
        SoundDesk.shared.play(.click)
        spot.press()
        return true
    }
}

private struct SpotKeysKey: EnvironmentKey { static let defaultValue: SpotKeys? = nil }
extension EnvironmentValues {
    var spotKeys: SpotKeys? {
        get { self[SpotKeysKey.self] }
        set { self[SpotKeysKey.self] = newValue }
    }
}

extension View {
    /// A control the arrow keys reach. `lit` draws it with the keys on it.
    func spot<Lit: View>(_ id: String, on: Bool = true, press: @escaping () -> Void, @ViewBuilder lit: @escaping (Self, Bool) -> Lit) -> some View {
        SpotView(id: id, on: on, press: press, content: self, lit: lit)
    }

    /// The same, with the keys shown as a ring's place would be: a quiet fill behind it.
    func spot(_ id: String, on: Bool = true, radius: CGFloat = 10, press: @escaping () -> Void) -> some View {
        spot(id, on: on, press: press) { view, lit in
            view.background(RoundedRectangle(cornerRadius: radius).fill(Theme.fillHover).padding(-4).opacity(lit ? 1 : 0)).animation(Motion.quick, value: lit)
        }
    }

    /// Arrows, Return and Escape for a page of spots. `typing`: a field on it has the keyboard, and the keys are the field's.
    /// Asked at each press: a panel opened from here hands its keys through the handlers as they were when it opened.
    func spotKeys(_ keys: SpotKeys, start: String? = nil, typing: @escaping () -> Bool = { false }, back: @escaping () -> Void, press: @escaping () -> Void = {}) -> some View {
        let off = { typing() || PanelKeys.shared.taken }
        return environment(\.spotKeys, keys)
            .onKeyPress(.escape) { off() ? .ignored : done(back) }
            .onKeyPress(.upArrow) { off() ? .ignored : done { keys.move(dx: 0, dy: -1, start: start) } }
            .onKeyPress(.downArrow) { off() ? .ignored : done { keys.move(dx: 0, dy: 1, start: start) } }
            .onKeyPress(.leftArrow) { off() ? .ignored : done { keys.move(dx: -1, dy: 0, start: start) } }
            .onKeyPress(.rightArrow) { off() ? .ignored : done { keys.move(dx: 1, dy: 0, start: start) } }
            .onKeyPress(keys: [.return, .space], phases: .down) { _ in off() ? .ignored : done { if !keys.press() { press() } } }
    }
}

private struct SpotView<Content: View, Lit: View>: View {
    let id: String
    let on: Bool
    let press: () -> Void
    let content: Content
    let lit: (Content, Bool) -> Lit
    @Environment(\.spotKeys) private var keys
    @State private var frame = CGRect.zero

    var body: some View {
        lit(content, on && keys?.light(id).on == true)
            .id(id)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0; tell() }
            .onAppear { tell() }
            .onChange(of: on) { tell() }
            .onDisappear { keys?.drop(id) }
    }

    private func tell() { on ? keys?.place(id, frame, press) : keys?.drop(id) }
}

@MainActor private func done(_ what: () -> Void) -> KeyPress.Result { what(); return .handled }
