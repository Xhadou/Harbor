import AppKit
import SwiftUI

// Harbor's own menus and panels (panel-kit.ts, account-menu, dropdown.tsx, context-menu). A window,
// and each sheet, has one host over everything in it; what opens a panel finds the host by the
// window it stands in. The page beneath keeps the keyboard while a menu is up: the keys are read
// before they reach it, so there is nothing to give back.

/// One open panel.
@MainActor
@Observable
final class Panel: Identifiable {
    enum Kind { case menu, popover }

    @ObservationIgnored let kind: Kind
    /// Something Harbor says by itself: the page goes on as if it weren't there.
    @ObservationIgnored let quiet: Bool
    @ObservationIgnored let from: () -> PanelPlace.From
    @ObservationIgnored var onClose: () -> Void = {}
    /// What Escape does before it closes the panel. True when that was something.
    @ObservationIgnored var escape: (() -> Bool)?
    /// Where it stands in the window, once it does.
    @ObservationIgnored var frame = CGRect.zero
    @ObservationIgnored var minWidth: CGFloat = 0
    /// rounded-2xl for the profile's, which stands by itself; less for a menu under a button.
    @ObservationIgnored var round = false
    private(set) var levels: [PanelLevel]
    fileprivate(set) var closing = false

    init(_ kind: Kind, quiet: Bool = false, from: @escaping () -> PanelPlace.From, content: @escaping () -> AnyView) {
        self.kind = kind
        self.quiet = quiet
        self.from = from
        levels = [PanelLevel(title: nil, content: content)]
    }

    var top: PanelLevel { levels[levels.count - 1] }
    @ObservationIgnored fileprivate var reduceMotion = false

    func enter(_ title: String, by key: Bool, _ content: @escaping () -> AnyView) {
        let next = PanelLevel(title: title, content: content)
        next.byKey = key
        withAnimation(Motion.pick(.timingCurve(0.3, 0, 0.1, 1, duration: 0.3), reduce: reduceMotion)) { levels.append(next) }
    }

    func leave() {
        guard levels.count > 1 else { return }
        withAnimation(Motion.pick(.timingCurve(0.3, 0, 0.1, 1, duration: 0.26), reduce: reduceMotion)) { _ = levels.removeLast() }
    }
}

/// A menu, or a menu inside it: its lines, top to bottom, and the one that is lit.
@MainActor
@Observable
final class PanelLevel: Identifiable {
    @ObservationIgnored let title: String?
    var content: () -> AnyView
    var lit: UUID?
    /// Counts the arrow keys: the pointer doesn't scroll the list.
    private(set) var walked = 0
    /// Opened with the keyboard, so a line is lit from the start.
    @ObservationIgnored var byKey = false
    @ObservationIgnored private var rows: [UUID: Row] = [:]
    @ObservationIgnored private var typed = (text: "", at: Date.distantPast)
    @ObservationIgnored private var walkedAt = Date.distantPast
    @ObservationIgnored private var left: Int?

    struct Row {
        var y: CGFloat = 0
        var title = ""
        var on = false
        var enabled = true
        var opens = false
        var press: () -> Void = {}
    }

    init(title: String?, content: @escaping () -> AnyView) {
        self.title = title
        self.content = content
    }

    func set(_ id: UUID, _ change: (inout Row) -> Void) { change(&rows[id, default: Row()]) }
    func drop(_ id: UUID) { rows[id] = nil; if lit == id { lit = nil } }

    /// The pointer lights a line, but not one that a key has just scrolled under it.
    func hover(_ id: UUID, _ inside: Bool) {
        guard walkedAt.timeIntervalSinceNow < -0.35 else { return }
        if inside { if lit != id { lit = id } } else if lit == id { lit = nil }
    }

    private var order: [(id: UUID, row: Row)] { rows.filter(\.value.enabled).sorted { $0.value.y < $1.value.y }.map { ($0.key, $0.value) } }
    var picked: UUID? { rows.first { $0.value.on }?.key }

    /// Its lines stand. With the keyboard one is lit: the one gone in by, the picked one, or the first under Back.
    func begin() {
        guard byKey, lit == nil else { return }
        let all = order
        lit = left.flatMap { all.indices.contains($0) ? all[$0].id : nil } ?? picked ?? (title == nil ? all.first : all.dropFirst().first)?.id
    }

    /// Into a menu inside this one, by this line.
    func leaves(by id: UUID) { left = order.firstIndex { $0.id == id } }

    func take(_ s: PanelStep, in panel: Panel) {
        byKey = true
        let all = order, now = lit.flatMap { l in all.firstIndex { $0.id == l } }
        switch s {
        case .move(let by): light(PanelStep.next(now, by, of: all.count), all)
        case .first: light(all.isEmpty ? nil : 0, all)
        case .last: light(all.isEmpty ? nil : all.count - 1, all)
        case .press: if let now { SoundDesk.shared.play(.open); all[now].row.press() }
        case .into: if let now, all[now].row.opens { all[now].row.press() }
        case .back: panel.leave()
        case .letter(let c):
            typed = (typed.at.timeIntervalSinceNow < -0.9 ? c : typed.text + c, .now)
            light(PanelStep.find(typed.text, in: all.map(\.row.title), after: now), all)
        case .close: break
        }
    }

    private func light(_ i: Int?, _ all: [(id: UUID, row: Row)]) {
        guard let i else { return }
        walkedAt = .now
        if lit != all[i].id { SoundDesk.shared.play(.step) }
        lit = all[i].id
        walked += 1
    }
}

@MainActor
@Observable
final class PanelDesk {
    private(set) var panels: [Panel] = []
    @ObservationIgnored weak var view: NSView?
    @ObservationIgnored private var monitor: Any?
    @ObservationIgnored private var watches: [any NSObjectProtocol] = []
    @ObservationIgnored fileprivate var rtl = false

    private static var all: [Weak] = []
    private struct Weak { weak var host: PanelDesk? }

    static func of(_ window: NSWindow?) -> PanelDesk? { window.flatMap { w in all.lazy.compactMap(\.host).last { $0.view?.window === w } } }

    /// A menu is open, or a panel that wasn't shown unasked: the keys belong to it. Monitors come in no
    /// known order, so those that read the keyboard themselves ask this first.
    static var hasKeys: Bool { all.contains { $0.host?.panels.contains { !$0.closing && !$0.quiet } == true } }

    init() {
        Self.all.removeAll { $0.host == nil }
        Self.all.append(Weak(host: self))
    }

    var open: [Panel] { panels.filter { !$0.closing } }

    func show(_ p: Panel) {
        p.reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        // A menu may stand over the panel it was opened in; anything else takes the place of what is up.
        if p.kind == .popover || open.last?.kind == .menu { open.forEach(close) }
        if let e = NSApp.currentEvent, e.type == .keyDown { p.top.byKey = true }
        // A page keeps the keys while a panel with fields in it is up, and Return would press what is behind it.
        if p.kind == .popover, !p.quiet { view?.window?.makeFirstResponder(nil); PanelKeys.shared.held += 1 }
        panels.append(p)
        watch()
    }

    func close(_ p: Panel) {
        guard !p.closing, panels.contains(where: { $0 === p }) else { return }
        p.closing = true
        if p.kind == .popover, !p.quiet { PanelKeys.shared.held -= 1 }
        p.onClose()
        if open.isEmpty { rest() }
    }

    func closeAll() { open.reversed().forEach(close) }
    /// Closed from inside it.
    static func closing(_ p: Panel) { all.lazy.compactMap(\.host).first { $0.panels.contains { $0 === p } }?.close(p) }
    func gone(_ p: Panel) { panels.removeAll { $0 === p } }

    // MARK: What reaches the window while one is up

    private func watch() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]) { [weak self] e in
            nonisolated(unsafe) let e = e
            return MainActor.assumeIsolated { self?.takes(e) == true } ? nil : e
        }
        let center = NotificationCenter.default
        func on(_ name: Notification.Name, _ mine: @escaping @MainActor (PanelDesk, NSWindow?) -> Void) {
            watches.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] n in
                let w = n.object as? NSWindow
                MainActor.assumeIsolated { if let self { mine(self, w) } }
            })
        }
        on(NSWindow.didResizeNotification) { h, w in if w === h.view?.window { h.closeAll() } }
        on(NSWindow.willCloseNotification) { h, w in if w === h.view?.window { h.closeAll() } }
        on(NSApplication.didResignActiveNotification) { h, _ in h.open.filter { $0.kind == .menu }.forEach(h.close) }
    }

    private func rest() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        watches.forEach(NotificationCenter.default.removeObserver)
        watches = []
    }

    /// True keeps the event from the page.
    private func takes(_ e: NSEvent) -> Bool {
        guard let top = open.last else { return false }
        guard let window = view?.window, e.window === window else {
            // Another window's: a menu there has no business staying.
            if e.type != .scrollWheel, e.type != .keyDown { closeAll() }
            return false
        }
        if e.type == .keyDown { return key(e, top) }
        let at = window.onPage(e.locationInWindow)
        guard let under = open.last(where: { $0.frame.contains(at) }) else {
            if e.type == .scrollWheel {
                // Shown unasked, it lets the page move, and would be left hanging over what comes up.
                if top.quiet, e.scrollingDeltaY != 0 { closeAll() }
                return !top.quiet
            }
            closeAll()
            // A right click elsewhere opens the menu there; any other only closes this one.
            return e.type == .leftMouseDown && !top.quiet
        }
        guard under !== top else { return false }
        if e.type == .scrollWheel { return true }
        open.drop(while: { $0 !== under }).dropFirst().forEach(close)
        return true
    }

    private func key(_ e: NSEvent, _ top: Panel) -> Bool {
        let command = e.modifierFlags.contains(.command)
        if e.keyCode == 53 {
            // While a word is being composed, Escape is the input method's.
            if (view?.window?.firstResponder as? NSTextView)?.hasMarkedText() == true { return false }
            if top.levels.count > 1 { top.leave() } else if top.escape?() != true { close(top) }
            return true
        }
        guard top.kind == .menu else { return false }
        if command || e.modifierFlags.contains(.control) { closeAll(); return false }
        if let s = PanelStep.read(code: e.keyCode, characters: e.charactersIgnoringModifiers, shift: e.modifierFlags.contains(.shift), rtl: rtl) { top.top.take(s, in: top) }
        return true
    }
}

/// Whether a panel with its own fields and lists is up: pages ask for the keyboard back when it goes.
@MainActor
@Observable
final class PanelKeys {
    static let shared = PanelKeys()
    fileprivate(set) var held = 0
    var taken: Bool { held > 0 }
}

// MARK: On screen

extension View {
    /// Where this window's panels are drawn: once at the root, and once inside each sheet. They close
    /// when `moment` changes: another page, or something playing.
    func panelHost(closesOn moment: some Equatable = 0) -> some View { modifier(PanelStage(moment: moment)) }
}

private struct PanelStage<Moment: Equatable>: ViewModifier {
    let moment: Moment
    @State private var host = PanelDesk()
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { geo in
                    ZStack(alignment: .topLeading) {
                        PanelDeskView(host: host).allowsHitTesting(false)
                        // Nothing beneath a menu lights up under the pointer.
                        if host.panels.contains(where: { !$0.closing && !$0.quiet }) { Color.clear.contentShape(Rectangle()).onHover { _ in } }
                        ForEach(host.panels) { PanelView(host: host, panel: $0, room: geo.size, direction: direction) }
                    }
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
                }
                // Places are measured from the window's left.
                .environment(\.layoutDirection, .leftToRight)
                .ignoresSafeArea()
            }
            .onChange(of: moment) { host.closeAll() }
            .onChange(of: direction, initial: true) { _, d in host.rtl = d == .rightToLeft }
            .onDisappear { host.closeAll() }
    }
}

private struct PanelDeskView: NSViewRepresentable {
    let host: PanelDesk
    func makeNSView(context: Context) -> NSView { let v = NSView(); host.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) { host.view = v }
}

private struct PanelView: View {
    let host: PanelDesk
    let panel: Panel
    let room: CGSize
    let direction: LayoutDirection
    /// What its content asks for.
    @State private var size: CGSize = .zero
    @State private var stage = Stage.measured
    @State private var corner: CGPoint?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private enum Stage { case measured, open, closed }

    /// A menu that is longer scrolls.
    private static let tallest: CGFloat = 520

    var body: some View {
        let menu = panel.kind == .menu
        let place = PanelPlace.find(panel.from(), size: CGSize(width: size.width, height: menu ? min(size.height, Self.tallest) : size.height), in: room, rtl: direction == .rightToLeft, kept: stage == .measured ? nil : corner)
        let still = reduceMotion || stage == .open
        let _ = (panel.frame = place.frame)
        content(place)
            .frame(width: size.width > 0 ? place.frame.width : nil, height: size.height > 0 ? place.frame.height : nil, alignment: .topLeading)
            .modifier(PanelGround(radius: panel.round ? 28 : Theme.panelRadius))
            .environment(\.layoutDirection, direction)
            .scaleEffect(still ? 1 : stage == .closed ? 0.9 : 0.82, anchor: UnitPoint(x: place.corner.x, y: place.corner.y))
            .opacity(stage == .open ? 1 : 0)
            .offset(x: place.frame.minX, y: place.frame.minY)
            .allowsHitTesting(!panel.closing)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(panel.quiet ? [] : .isModal)
            .accessibilityHidden(panel.closing)
            .onChange(of: size) { old, new in
                guard stage == .measured, new.width > 0, new.height > 0 else { return }
                corner = PanelPlace.find(panel.from(), size: CGSize(width: new.width, height: menu ? min(new.height, Self.tallest) : new.height), in: room, rtl: direction == .rightToLeft).corner
                withAnimation(reduceMotion ? Motion.reduced : .timingCurve(0.2, 0.9, 0.25, 1.06, duration: 0.3)) { stage = .open }
                if !panel.quiet { AccessibilityNotification.ScreenChanged().post() }
            }
            .onChange(of: panel.closing, initial: true) { _, closing in
                guard closing else { return }
                withAnimation(reduceMotion ? Motion.reduced : .timingCurve(0.4, 0, 0.9, 0.5, duration: 0.18)) { stage = .closed } completion: { host.gone(panel) }
            }
    }

    @ViewBuilder private func content(_ place: PanelPlace) -> some View {
        if panel.kind == .menu {
            ZStack(alignment: .topLeading) {
                ForEach(Array(panel.levels.enumerated()), id: \.element.id) { i, level in
                    let top = i == panel.levels.count - 1
                    if top {
                        MenuList(panel: panel, level: level, widest: min(PanelLook.widest, room.width - PanelPlace.edge * 2)) { s in measure(s) }
                            .sounds(.open)
                            .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: i == 0 ? .leading : .trailing)))
                    }
                }
            }
        } else {
            PanelFit(most: CGSize(width: room.width - PanelPlace.edge * 2, height: room.height - PanelPlace.edge * 2)) { panel.top.content() }
                .sounds(.open)
                .environment(\.panel, panel)
                .onGeometryChange(for: CGSize.self, of: \.size) { measure($0) }
        }
    }

    private func measure(_ s: CGSize) {
        guard s != size else { return }
        // Going into a menu inside it, the panel takes that one's size as the lines slide.
        if stage == .open, panel.kind == .menu, !reduceMotion { withAnimation(.timingCurve(0.3, 0, 0.1, 1, duration: 0.3)) { size = s } } else { size = s }
    }
}

/// As large as its content wants to be, and no larger than the window has room for.
private struct PanelFit: Layout {
    let most: CGSize

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard let v = subviews.first else { return .zero }
        let own = v.sizeThatFits(.unspecified)
        guard own.width > most.width || own.height > most.height else { return own }
        let less = v.sizeThatFits(ProposedViewSize(width: min(own.width, most.width), height: min(own.height, most.height)))
        return CGSize(width: min(less.width, most.width), height: min(less.height, most.height))
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let s = sizeThatFits(proposal: proposal, subviews: subviews, cache: &cache)
        subviews.first?.place(at: b.origin, proposal: ProposedViewSize(s))
    }
}

/// PANEL: nearly opaque over a blur, a hairline round it, a deep shadow.
struct PanelGround: ViewModifier {
    var radius = Theme.panelRadius
    @Environment(\.accessibilityReduceTransparency) private var solid

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background { Theme.elevated.opacity(solid ? 1 : 0.86).background(.ultraThinMaterial) }
            .clipShape(shape)
            .overlay(shape.strokeBorder(PanelLook.edge, lineWidth: 1).allowsHitTesting(false))
            // The shadow by itself, with the panel's shape cut out: the blur has to see the page through it.
            .background {
                shape.fill(.black)
                    .shadow(color: .black.opacity(0.28), radius: 5, y: 2)
                    .shadow(color: .black.opacity(0.6), radius: 26, y: 18)
                    .overlay(shape.fill(.black).blendMode(.destinationOut))
                    .compositingGroup()
                    .allowsHitTesting(false)
            }
    }
}

extension EnvironmentValues {
    @Entry var panel: Panel?
    @Entry var panelLevel: PanelLevel?
}

extension View {
    /// Inside a panel: what Escape goes back from first.
    func panelEscape(_ active: Bool, _ back: @escaping () -> Void) -> some View { modifier(PanelEscape(active: active, back: back)) }
}

private struct PanelEscape: ViewModifier {
    let active: Bool
    let back: () -> Void
    @Environment(\.panel) private var panel

    func body(content: Content) -> some View {
        content.onChange(of: active, initial: true) { _, on in panel?.escape = on ? { back(); return true } : nil }
    }
}
