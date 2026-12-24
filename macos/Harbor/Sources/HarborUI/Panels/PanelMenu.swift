import AppKit
import SwiftUI

/// A button that opens a menu; the label keeps whatever button style it is given. Inside another
/// menu it is a line that slides its own in.
struct PanelMenu<Label: View, Content: View>: View {
    private let title: String
    private let pane: (() -> CGRect)?
    private let told: ((Bool) -> Void)?
    private let content: () -> Content
    private let label: Label
    @State private var open = false
    @Environment(\.panel) private var panel
    @Environment(\.panelLevel) private var level

    /// `pane`: it opens beside this, near its foot, and not at the button.
    /// `told`: hears when it opens and closes.
    init(title: String = "", pane: (() -> CGRect)? = nil, told: ((Bool) -> Void)? = nil, @ViewBuilder content: @escaping () -> Content, @ViewBuilder label: () -> Label) {
        self.title = title
        self.pane = pane
        self.told = told
        self.content = content
        self.label = label()
    }

    var body: some View {
        if let panel, level != nil {
            MenuRow(end: .into, press: { byKey in panel.enter(title, by: byKey) { AnyView(content()) } }) { label }
        } else {
            Button { open = true } label: { label }
                .background { if open { PanelSeat(open: $open, kind: .menu, pane: pane, content: content) } }
                .onChange(of: open) { _, now in told?(now) }
        }
    }
}

extension PanelMenu where Label == SpokenLabel<SwiftUI.Label<Text, Image>> {
    init(_ title: String, systemImage: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, content: content) { SpokenLabel(title: title, shown: SwiftUI.Label(title, systemImage: systemImage)) }
    }
}

extension PanelMenu where Label == SpokenLabel<Text> {
    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.init(title: title, content: content) { SpokenLabel(title: title, shown: Text(title)) }
    }
}

extension View {
    /// The menu under a right click. Nothing of it is made before that.
    /// `when`: whether there is one to have just now.
    func panelMenu<C: View>(when: @escaping () -> Bool = { true }, @ViewBuilder _ content: @escaping () -> C) -> some View { modifier(PanelRightClick(when: when, content: content)) }

    /// The right button on this view, for one that shows something other than a menu.
    func secondClick(_ clicked: @escaping (CGPoint) -> Void) -> some View { gesture(SecondClick(clicked: clicked)) }

    /// A panel of this view's own, under it or beside it. `quiet`: shown unasked, so the page keeps its keys.
    func panelPopover<C: View>(isPresented: Binding<Bool>, beside: Bool = false, quiet: Bool = false, @ViewBuilder content: @escaping () -> C) -> some View {
        background { if isPresented.wrappedValue { PanelSeat(open: isPresented, kind: .popover, beside: beside, quiet: quiet, content: content) } }
    }
}

// MARK: Right click

private struct PanelRightClick<C: View>: ViewModifier {
    let when: () -> Bool
    let content: () -> C
    @State private var at: CGPoint?

    func body(content view: Content) -> some View {
        view
            .contentShape(Rectangle())
            .gesture(SecondClick { if when() { at = $0 } })
            .accessibilityAction(.showMenu) { if when() { at = .zero } }
            .background {
                if at != nil { PanelSeat(open: Binding(get: { at != nil }, set: { if !$0 { at = nil } }), kind: .menu, point: at, content: content) }
            }
    }
}

/// The right button, or the left one with Control. Read by the window when it is pressed; a card
/// carries nothing for it that a scroll would have to move.
private struct SecondClick: NSGestureRecognizerRepresentable {
    /// Where, from the window's top left.
    let clicked: (CGPoint) -> Void

    func makeNSGestureRecognizer(context: Context) -> Reader { Reader() }

    func handleNSGestureRecognizerAction(_ r: Reader, context: Context) {
        if r.state == .recognized || r.state == .ended { clicked(r.at) }
    }

    final class Reader: NSGestureRecognizer {
        private(set) var at = CGPoint.zero

        init() {
            super.init(target: nil, action: nil)
            delaysPrimaryMouseButtonEvents = false
            delaysSecondaryMouseButtonEvents = false
        }

        required init?(coder: NSCoder) { nil }

        override func rightMouseDown(with e: NSEvent) { take(e) }
        override func mouseDown(with e: NSEvent) { if e.modifierFlags.contains(.control) { take(e) } else { state = .failed } }
        override func otherMouseDown(with e: NSEvent) { state = .failed }

        private func take(_ e: NSEvent) {
            // A field being typed in has the system's own menu.
            if let w = view?.window, let words = w.firstResponder as? NSTextView, words.bounds.contains(words.convert(e.locationInWindow, from: nil)) { state = .failed; return }
            at = CGPoint(x: e.locationInWindow.x, y: (view?.window?.contentView?.bounds.height ?? 0) - e.locationInWindow.y)
            state = .recognized
        }
    }
}

// MARK: From the view to the host

/// Stands behind what was pressed while its panel is up: it knows the place, hands over what the
/// panel shows, with everything that view was given, and takes the panel along when it goes.
private struct PanelSeat<C: View>: View {
    @Binding var open: Bool
    let kind: Panel.Kind
    var beside = false
    var quiet = false
    var pane: (() -> CGRect)?
    /// Where the pointer was; zero is the middle of the view.
    var point: CGPoint?
    let content: () -> C
    @Environment(\.self) private var given
    @State private var held = Held()

    @MainActor private final class Held { var panel: Panel? }
    /// Never equal, so what is written for a change of it runs whenever the view is drawn anew.
    private struct Always: Equatable { static func == (a: Always, b: Always) -> Bool { false } }

    var body: some View {
        PanelSpot(show: show, gone: { v in held.panel.map { PanelDesk.of(v)?.close($0) } })
            .allowsHitTesting(false).accessibilityHidden(true)
            .onChange(of: Always()) { held.panel?.levels[0].content = shown }
    }

    private var shown: () -> AnyView {
        var given = given
        given.panel = nil
        given.panelLevel = nil
        let kind = kind, panel = held.panel, content = content
        return { [weak panel] in
            var given = given
            given.panel = panel
            if kind == .menu { given.panelLevel = panel?.levels.first }
            return AnyView(content().environment(\.self, given))
        }
    }

    private func show(_ v: NSView) {
        guard held.panel == nil else { return }
        guard let host = PanelDesk.of(v.window) else { return open = false }
        var last = v.placeInWindow ?? .zero
        let point = point, beside = beside, pane = pane
        let p = Panel(kind, quiet: quiet, from: { [weak v] in
            if let pane { return .pane(pane()) }
            if let point, point != .zero { return .point(point) }
            last = v?.placeInWindow ?? last
            if point != nil { return .point(CGPoint(x: last.midX, y: last.midY)) }
            return beside ? .beside(last) : .under(last)
        }, content: { AnyView(EmptyView()) })
        if kind == .menu, point == nil { p.minWidth = min(last.width, 320) }
        p.round = pane != nil
        held.panel = p
        p.levels[0].content = shown
        p.onClose = { open = false }
        host.show(p)
    }
}

/// A place in the window, for a panel to stand at.
private struct PanelSpot: NSViewRepresentable {
    let show: (NSView) -> Void
    let gone: (NSWindow?) -> Void

    final class Spot: NSView {
        var show: ((NSView) -> Void)?
        var gone: ((NSWindow?) -> Void)?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        override func viewWillMove(toWindow new: NSWindow?) {
            super.viewWillMove(toWindow: new)
            guard new == nil, let old = window else { return }
            let gone = gone
            Task { @MainActor in gone?(old) }
        }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // Its place is known once this turn's layout is done.
            if window != nil { Task { @MainActor [weak self] in if let self, self.window != nil { self.show?(self) } } }
        }
    }

    func makeNSView(context: Context) -> Spot { let v = Spot(); v.show = show; v.gone = gone; return v }
    func updateNSView(_ v: Spot, context: Context) { v.show = show; v.gone = gone }
}

extension NSView {
    /// Where it is, from the window's top left.
    var placeInWindow: CGRect? {
        guard let content = window?.contentView else { return nil }
        let r = convert(bounds, to: nil)
        return CGRect(x: r.minX, y: content.bounds.height - r.maxY, width: r.width, height: r.height)
    }
}
