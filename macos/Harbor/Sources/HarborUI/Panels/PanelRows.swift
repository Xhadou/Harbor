import HarborKit
import SwiftUI

/// The measures and colours of panel-kit.ts and account-menu.
enum PanelLook {
    static let edge = Color(hex: 0x3D3E40, alpha: 0.55), edgeSoft = Color(hex: 0x3D3E40, alpha: 0.5)
    static let widest: CGFloat = 360, narrowest: CGFloat = 200
    static let inset: CGFloat = 6
    nonisolated static let space = "panel"
    static let font = Font.system(size: 13.5)
}

// MARK: The list

/// A menu's lines, one under another, each coming in a moment after the one above it. Whatever a
/// system menu is made of can stand here: Button, Toggle, Section, PanelMenu, and `PanelRule` for its Divider.
struct MenuList: View {
    let panel: Panel
    let level: PanelLevel
    let widest: CGFloat
    let measured: (CGSize) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                PanelColumn(least: min(max(panel.minWidth, PanelLook.narrowest), widest), most: widest) {
                    if let title = level.title { BackRow(panel: panel, title: title) }
                    PanelLines(first: level.title == nil ? 0 : 1) { level.content() }
                }
                .buttonStyle(MenuRowStyle())
                .toggleStyle(MenuToggleStyle())
                .labelStyle(MenuLabelStyle())
                .environment(\.panel, panel)
                .environment(\.panelLevel, level)
                .coordinateSpace(.named(PanelLook.space))
                .padding(PanelLook.inset)
                .fixedSize()
                .onGeometryChange(for: CGSize.self, of: \.size, action: measured)
            }
            .scrollIndicators(.automatic)
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: level.walked) { if let l = level.lit { withAnimation(Motion.quick) { proxy.scrollTo(l) } } }
            .task {
                try? await Task.sleep(for: .milliseconds(30))
                level.begin()
                // A long list begins at what is picked.
                if let p = level.lit ?? level.picked { proxy.scrollTo(p, anchor: .center) }
            }
        }
    }
}

/// Draws what the menu holds: section headings as labels, and no rule at an end or beside another.
private struct PanelLines<Content: View>: View {
    let first: Int
    @ViewBuilder let content: Content

    var body: some View {
        Group(sections: content) { sections in
            let lines = Self.lines(sections)
            ForEach(Array(lines.enumerated()), id: \.element.id) { i, l in
                Group {
                    if let h = l.heading { PanelHeading { h } } else if let v = l.view { v }
                    if l.rule { RuleLine() }
                }
                .modifier(Arrives(at: first + i))
            }
        }
    }

    private struct Line: Identifiable {
        var id: AnyHashable
        var heading: SubviewsCollection?
        var view: Subview?
        var rule = false
    }

    private static func lines(_ sections: SectionCollection) -> [Line] {
        var out: [Line] = []
        for s in sections {
            if !s.header.isEmpty {
                if let l = out.last, !l.rule { out.append(Line(id: AnyHashable("rule-\(out.count)"), rule: true)) }
                out.append(Line(id: AnyHashable("heading-\(out.count)"), heading: s.header))
            }
            for v in s.content {
                guard v.containerValues.isPanelRule else { out.append(Line(id: AnyHashable(v.id), view: v)); continue }
                if let l = out.last, !l.rule { out.append(Line(id: AnyHashable(v.id), rule: true)) }
            }
        }
        if out.last?.rule == true { out.removeLast() }
        return out
    }
}

/// account-menu-row: 5 points up and in, 28 ms after the one above. Those far down come together.
private struct Arrives: ViewModifier {
    let at: Int
    @State private var here = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .opacity(here || reduceMotion ? 1 : 0)
            .offset(y: here || reduceMotion ? 0 : 5)
            .onAppear { withAnimation(.timingCurve(0.16, 1, 0.3, 1, duration: 0.32).delay(0.07 + Double(min(at, 12)) * 0.028)) { here = true } }
    }
}

/// As wide as its longest line, within limits, and every line as wide as that.
private struct PanelColumn: Layout {
    let least: CGFloat, most: CGFloat

    private func width(_ v: Subviews) -> CGFloat { min(most, max(least, v.map { $0.sizeThatFits(.unspecified).width }.max() ?? 0).rounded(.up)) }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = width(subviews)
        return CGSize(width: w, height: subviews.reduce(0) { $0 + $1.sizeThatFits(.init(width: w, height: nil)).height })
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = b.minY
        for v in subviews {
            let h = v.sizeThatFits(.init(width: b.width, height: nil)).height
            v.place(at: CGPoint(x: b.minX, y: y), proposal: .init(width: b.width, height: h))
            y += h
        }
    }
}

// MARK: Lines

extension ContainerValues {
    @Entry fileprivate var isPanelRule = false
}

/// The hairline between two groups of a menu.
struct PanelRule: View {
    var body: some View { RuleLine().containerValue(\.isPanelRule, true) }
}

private struct RuleLine: View {
    var body: some View { Rectangle().fill(PanelLook.edgeSoft).frame(height: 1).padding(.horizontal, 8).padding(.vertical, 6).accessibilityHidden(true) }
}

/// PANEL_LABEL: a group's name, small and spaced.
struct PanelHeading<Content: View>: View {
    @ViewBuilder let content: Content
    @Environment(\.layoutDirection) private var direction

    var body: some View {
        content.font(.system(size: 10.5, weight: .bold)).textCase(.uppercase).tracking(direction == .rightToLeft ? 0 : 1.7).foregroundStyle(Theme.inkSubtle).lineLimit(1)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }
}

/// PANEL_ROW: quiet words that come up on a ground under the pointer or the keys.
struct MenuRow<Label: View>: View {
    enum End { case nothing, tick, into }

    var end = End.nothing
    var danger = false
    /// Keeps the menu open: one of several that can be on together.
    var stays = false
    let press: (_ byKey: Bool) -> Void
    @ViewBuilder let label: Label

    @State private var id = UUID()
    @State private var title = ""
    @Environment(\.panel) private var panel
    @Environment(\.panelLevel) private var level
    @Environment(\.isEnabled) private var enabled

    var body: some View {
        let lit = enabled && level?.lit == id
        let _ = level?.set(id) { r in r.title = title; r.on = end == .tick; r.enabled = enabled; r.opens = end == .into; r.press = { go(true) } }
        Button { go(false) } label: {
            HStack(spacing: 12) {
                label.frame(maxWidth: .infinity, alignment: .leading)
                switch end {
                case .nothing: EmptyView()
                case .tick: Image(systemName: "checkmark").font(.system(size: 11.5, weight: .bold)).foregroundStyle(Theme.ink).transition(.opacity)
                case .into: Image(systemName: "chevron.forward").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(Theme.inkSubtle)
                }
            }
        }
        .buttonStyle(MenuRowLook(lit: lit, danger: danger, on: end == .tick, radius: panel?.round == true ? 14 : 8))
        .opacity(enabled ? 1 : 0.4)
        .onHover { level?.hover(id, $0) }
        .onPreferenceChange(PanelTitle.self) { title = $0 }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named(PanelLook.space)).minY } action: { y in level?.set(id) { $0.y = y } }
        .onDisappear { level?.drop(id) }
        .accessibilityAddTraits(end == .tick ? .isSelected : [])
        .id(id)
    }

    private func go(_ byKey: Bool) {
        guard enabled else { return }
        if end == .into { level?.leaves(by: id) } else if !stays, let panel { PanelDesk.closing(panel) }
        press(byKey)
    }
}

private struct MenuRowLook: ButtonStyle {
    let lit: Bool, danger: Bool, on: Bool
    let radius: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(PanelLook.font)
            .foregroundStyle(danger ? Theme.danger : lit || on ? Theme.ink : Theme.inkMuted)
            .lineLimit(2).multilineTextAlignment(.leading)
            .padding(.horizontal, 10).padding(.vertical, 8)
            .frame(minHeight: 36)
            .background((danger ? Theme.danger.opacity(0.12) : Theme.raised).opacity(lit ? configuration.isPressed ? 0.7 : 1 : 0), in: .rect(cornerRadius: radius, style: .continuous))
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: lit)
    }
}

/// An ordinary button, in a menu.
private struct MenuRowStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        MenuRow(danger: configuration.role == .destructive, press: { _ in configuration.trigger() }) { configuration.label }
    }
}

/// One that can be on: a tick at the end.
private struct MenuToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { MenuToggle(configuration: configuration) }
}

private struct MenuToggle: View {
    let configuration: ToggleStyleConfiguration
    @Environment(\.panelStays) private var stays

    var body: some View {
        MenuRow(end: configuration.isOn ? .tick : .nothing, stays: stays, press: { _ in configuration.isOn.toggle() }) { configuration.label }
            .animation(Motion.quick, value: configuration.isOn)
            .accessibilityAddTraits(.isToggle)
    }
}

extension EnvironmentValues {
    /// Picking one leaves the menu open, where several can be on.
    @Entry var panelStays = false
}

private struct MenuLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 11) {
            configuration.icon.font(.system(size: 14)).foregroundStyle(Theme.inkSubtle).frame(width: 18)
            configuration.title
        }
    }
}

/// Back out of a menu inside this one.
private struct BackRow: View {
    let panel: Panel
    let title: String

    var body: some View {
        VStack(spacing: 0) {
            MenuRow(stays: true, press: { _ in panel.leave() }) {
                HStack(spacing: 9) {
                    Image(systemName: "chevron.backward").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.inkSubtle)
                    Text(title).fontWeight(.semibold).foregroundStyle(Theme.ink).lineLimit(1)
                }
            }
            .accessibilityLabel("\(tr("Back")), \(title)")
            RuleLine()
        }
    }
}

// MARK: What a line is called, for the letter keys

private struct PanelTitle: PreferenceKey {
    static let defaultValue = ""
    static func reduce(value: inout String, nextValue: () -> String) { if value.isEmpty { value = nextValue() } }
}

/// A button's words, kept beside the drawn ones: a style is given a label it can't read.
struct SpokenLabel<Shown: View>: View {
    let title: String
    let shown: Shown

    var body: some View { shown.preference(key: PanelTitle.self, value: title) }
}

// These take the place of SwiftUI's own for a plain String, so every menu written the usual way has its letters.
extension Button where Label == SpokenLabel<Text> {
    @MainActor init(_ title: String, role: ButtonRole? = nil, action: @escaping @MainActor () -> Void) { self.init(role: role, action: action) { SpokenLabel(title: title, shown: Text(title)) } }
}

extension Button where Label == SpokenLabel<SwiftUI.Label<Text, Image>> {
    @MainActor init(_ title: String, systemImage: String, role: ButtonRole? = nil, action: @escaping @MainActor () -> Void) {
        self.init(role: role, action: action) { SpokenLabel(title: title, shown: SwiftUI.Label(title, systemImage: systemImage)) }
    }
}

extension Toggle where Label == SpokenLabel<Text> {
    @MainActor init(_ title: String, isOn: Binding<Bool>) { self.init(isOn: isOn) { SpokenLabel(title: title, shown: Text(title)) } }
}

/// One of several, of which one is picked.
struct PanelChoice: View {
    let title: String
    let on: Bool
    let pick: () -> Void

    init(_ title: String, on: Bool, pick: @escaping () -> Void) { self.title = title; self.on = on; self.pick = pick }

    var body: some View { MenuRow(end: on ? .tick : .nothing, press: { _ in pick() }) { SpokenLabel(title: title, shown: Text(title)) } }
}

/// Something a menu says that can't be pressed.
struct PanelWords: View {
    let words: String
    init(_ words: String) { self.words = words }

    var body: some View {
        Text(words).font(.system(size: 12.5)).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 10).padding(.vertical, 8).frame(maxWidth: .infinity, alignment: .leading)
    }
}
