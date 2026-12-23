import AppKit
import HarborKit
import SwiftUI

// The pieces every Settings page is made of: rows on the canvas with a hairline between them, white
// switches, system menus. Rows tell `SettingsKeys` where they are, so the arrow keys can move
// among them and Return can press the one that is lit.

/// Which rows are on screen, top to bottom, and the one the keyboard is on.
@MainActor
@Observable
final class SettingsKeys {
    var lit: String?
    @ObservationIgnored private var rows: [String: Row] = [:]

    struct Row {
        var frame: CGRect
        var press: (() -> Void)?
        var step: ((Int) -> Void)?
    }

    func place(_ id: String, _ row: Row) { rows[id] = row }

    /// What a press does follows what the row shows; not observed, so a row may say it while it draws.
    func refresh(_ id: String, press: (() -> Void)?, step: ((Int) -> Void)?) {
        rows[id]?.press = press
        rows[id]?.step = step
    }

    func drop(_ id: String) {
        rows[id] = nil
        if lit == id { lit = nil }
    }

    func clear() { lit = nil }

    /// The next row up or down, by where the rows stand.
    func move(_ by: Int) {
        let order = rows.sorted { $0.value.frame.minY < $1.value.frame.minY }.map(\.key)
        guard !order.isEmpty else { return }
        guard let now = lit.flatMap({ order.firstIndex(of: $0) }) else {
            lit = by > 0 ? order.first : order.last
            return
        }
        lit = order[min(max(now + by, 0), order.count - 1)]
    }

    func press() { lit.flatMap { rows[$0] }?.press?() }
    func step(_ by: Int) { lit.flatMap { rows[$0] }?.step?(by) }
}

private struct SettingsKeysKey: EnvironmentKey { static let defaultValue: SettingsKeys? = nil }
extension EnvironmentValues {
    var settingsKeys: SettingsKeys? {
        get { self[SettingsKeysKey.self] }
        set { self[SettingsKeysKey.self] = newValue }
    }
}

// MARK: Rows

/// A title, what it means, and its control at the end. With `press` the whole row is a button.
struct SettingLine<Lead: View, Control: View>: View {
    let id: String
    let title: String
    var desc: String?
    var danger = false
    var press: (() -> Void)?
    var step: ((Int) -> Void)?
    @ViewBuilder var lead: Lead
    @ViewBuilder var control: Control

    @Environment(\.settingsKeys) private var keys
    @State private var hovered = false
    @State private var frame: CGRect = .zero
    @State private var hasField = false

    var body: some View {
        let lit = keys?.lit == id
        let _ = keys?.refresh(id, press: press, step: step)
        LineLayout(words: Lead.self == EmptyView.self ? 190 : 250) {
            HStack(spacing: 14) {
                lead
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(danger ? Theme.danger : Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    if let desc, !desc.isEmpty {
                        Text(desc).font(.system(size: 13)).foregroundStyle(Theme.inkMuted).lineSpacing(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: 620, alignment: .leading)
            }
            HStack(spacing: 8) { control }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 14)
        .frame(minHeight: 60)
        .background(RoundedRectangle(cornerRadius: 10).fill(Theme.elevated.opacity(lit || (hovered && press != nil) ? 1 : 0)))
        .contentShape(Rectangle())
        .onTapGesture { press?() }
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.15), value: hovered)
        .animation(.easeOut(duration: 0.15), value: lit)
        .id(id)
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .named("settings")) } action: { frame = $0; tell() }
        .onAppear { tell() }
        .onDisappear { keys?.drop(id) }
        .onPreferenceChange(FieldInRow.self) { hasField = $0 }
        // A field has to stay an element of its own, or nothing but the pointer reaches it.
        .accessibilityElement(children: hasField ? .contain : .combine)
        .modifier(RowPress(press: hasField ? nil : press))
    }

    private func tell() { keys?.place(id, .init(frame: frame, press: press, step: step)) }
}

/// A line's words with its control at the end, or under them where it would leave the words no room.
private struct LineLayout: Layout {
    /// The least the words keep beside the control.
    let words: CGFloat
    private static let gap: CGFloat = 24, below: CGFloat = 12

    private struct Fit { var words: CGSize; var control: CGSize; var under: Bool }

    private func fit(_ width: CGFloat?, _ views: Subviews) -> Fit {
        let own = views[1].sizeThatFits(.unspecified)
        guard let width, width.isFinite else { return Fit(words: views[0].sizeThatFits(.unspecified), control: own, under: false) }
        guard own.width > 0 else { return Fit(words: views[0].sizeThatFits(.init(width: width, height: nil)), control: .zero, under: false) }
        let left = width - own.width - Self.gap
        if left >= min(words, views[0].sizeThatFits(.unspecified).width) {
            return Fit(words: views[0].sizeThatFits(.init(width: left, height: nil)), control: own, under: false)
        }
        return Fit(words: views[0].sizeThatFits(.init(width: width, height: nil)), control: views[1].sizeThatFits(.init(width: min(own.width, width), height: nil)), under: true)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let f = fit(proposal.width, subviews)
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? f.words.width + (f.control.width > 0 ? Self.gap + f.control.width : 0)
        return CGSize(width: width, height: f.under ? f.words.height + Self.below + f.control.height : max(f.words.height, f.control.height))
    }

    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let f = fit(b.width, subviews)
        subviews[0].place(at: CGPoint(x: b.minX, y: f.under ? b.minY : b.midY - f.words.height / 2), proposal: .init(f.words))
        subviews[1].place(at: f.under ? CGPoint(x: b.minX, y: b.maxY - f.control.height) : CGPoint(x: b.maxX - f.control.width, y: b.midY - f.control.height / 2), proposal: .init(f.control))
    }
}

private struct FieldInRow: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

/// The row's press for VoiceOver, also where the control is only a chevron.
private struct RowPress: ViewModifier {
    let press: (() -> Void)?
    func body(content: Content) -> some View {
        if let press { content.accessibilityAddTraits(.isButton).accessibilityAction { press() } } else { content }
    }
}

extension SettingLine where Lead == EmptyView {
    init(id: String, title: String, desc: String? = nil, danger: Bool = false, press: (() -> Void)? = nil, step: ((Int) -> Void)? = nil,
         @ViewBuilder control: () -> Control) {
        self.init(id: id, title: title, desc: desc, danger: danger, press: press, step: step, lead: { EmptyView() }, control: control)
    }
}

/// Rows with a hairline between them.
struct SettingLines<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group(subviews: content) { rows in
                ForEach(Array(rows.enumerated()), id: \.element.id) { i, row in
                    if i > 0 { Rectangle().fill(Theme.ink.opacity(0.05)).frame(height: 1).padding(.horizontal, 14) }
                    row
                }
            }
        }
        .padding(.horizontal, -14)
    }
}

struct SettingHeading: View {
    var title: String?
    var subtitle: String?
    var group: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let title { Text(title).font(.system(size: 20, weight: .semibold)).foregroundStyle(Theme.ink) }
            if let subtitle {
                Text(subtitle).font(.system(size: 13.5)).foregroundStyle(Theme.inkMuted).lineSpacing(2)
                    .frame(maxWidth: 640, alignment: .leading).fixedSize(horizontal: false, vertical: true)
            }
            if let group {
                Text(group).font(.system(size: 13, weight: .heavy)).textCase(.uppercase).foregroundStyle(Theme.inkSubtle)
            }
        }
    }
}

// MARK: Controls

/// On is a white track with a dark knob, as in the released app; the system's own would be blue.
struct WhiteSwitch: View {
    let on: Bool
    let flip: () -> Void

    var body: some View {
        Button(action: flip) {
            Capsule().fill(on ? Theme.ink : Theme.edge)
                .frame(width: 42, height: 25)
                .overlay(alignment: on ? .trailing : .leading) {
                    Circle().fill(on ? Theme.canvas : Theme.ink).frame(width: 19, height: 19).padding(3)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .animation(Motion.quick, value: on)
        .accessibilityAddTraits(on ? [.isToggle, .isSelected] : .isToggle)
    }
}

/// The same switch beside its words, for a popover.
struct InkToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) { configuration.label }.frame(maxWidth: .infinity, alignment: .leading)
            WhiteSwitch(on: configuration.isOn) { configuration.isOn.toggle() }
        }
    }
}

/// Choices side by side; the picked one is filled with ink.
struct Segments<Value: Hashable>: View {
    let options: [(Value, String)]
    let picked: Value?
    let pick: (Value) -> Void
    @Namespace private var space

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.0) { value, label in
                let on = value == picked
                Button { pick(value) } label: {
                    Text(label)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(on ? Theme.canvas : Theme.inkMuted)
                        .lineLimit(1)
                        .padding(.horizontal, 14).frame(height: 30)
                        .background { if on { RoundedRectangle(cornerRadius: 8).fill(Theme.ink).matchedGeometryEffect(id: "on", in: space) } }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Theme.elevated, in: .rect(cornerRadius: 11))
        .fixedSize()
        .animation(Motion.quick, value: picked)
    }
}

/// A button of the page: filled with ink for the main one, a quiet fill for the rest.
struct SettingButtonStyle: ButtonStyle {
    var main = false
    var danger = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.keyLit) private var lit
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        let hovered = over || lit
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(main ? Theme.canvas : danger ? Theme.danger : Theme.ink)
            .padding(.horizontal, 16).frame(height: 34)
            .background(main ? Theme.ink.opacity(hovered ? 0.88 : 1) : Theme.ink.opacity(hovered ? 0.13 : 0.08), in: .rect(cornerRadius: 10))
            .opacity(enabled ? configuration.isPressed ? 0.75 : 1 : 0.45)
            .fixedSize()
            .contentShape(Rectangle())
            .onHover { over = $0 }
            .animation(.easeOut(duration: 0.15), value: hovered)
    }
}

extension ButtonStyle where Self == SettingButtonStyle {
    static var setting: SettingButtonStyle { .init() }
    static var settingMain: SettingButtonStyle { .init(main: true) }
    static var settingDanger: SettingButtonStyle { .init(danger: true) }
}

/// A round symbol button at a row's end: move, remove, rename.
struct SettingIcon: View {
    let symbol: String
    let label: String
    var danger = false
    let action: () -> Void
    @Environment(\.isEnabled) private var enabled
    @Environment(\.keyLit) private var lit
    @State private var over = false

    var body: some View {
        let hovered = over || lit
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .foregroundStyle(danger && hovered ? Theme.danger : hovered ? Theme.ink : Theme.inkMuted)
                .frame(width: 30, height: 30)
                .background(Circle().fill(Theme.raised.opacity(hovered ? 1 : 0)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 1 : 0.3)
        .onHover { over = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

/// The system's menu under a button that says what is picked; `opener` opens it from the keyboard.
struct MenuButton: View {
    let label: String
    let items: [MenuItem]
    let opener: MenuOpener

    struct MenuItem {
        var title: String
        var on = false
        var image: NSImage?
        var danger = false
        /// Smaller, under the title.
        var note: String?
        /// A menu inside this one.
        var children: [MenuItem] = []
        var action: () -> Void = {}

        static var line: MenuItem { MenuItem(title: "") }
    }

    var body: some View {
        Button { opener.open(items) } label: {
            HStack(spacing: 8) {
                Text(label).font(.system(size: 13, weight: .medium)).lineLimit(1)
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.inkMuted)
            }
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 14).frame(height: 34)
            .background(Theme.ink.opacity(0.08), in: .rect(cornerRadius: 10))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .background(MenuAnchor(opener: opener))
    }
}

@MainActor
final class MenuOpener: NSObject {
    fileprivate weak var view: NSView?
    private var actions: [() -> Void] = []

    /// `under`: below the button instead of over it, for one that doesn't say what is picked.
    func open(_ items: [MenuButton.MenuItem], under: Bool = false) {
        actions = []
        let menu = menu(items)
        let picked = under ? nil : menu.items.last { $0.state == .on }
        // On the next turn: the menu runs its own loop, which must not start inside a view's update.
        Task { @MainActor in
            guard let view else { return }
            let y = under ? view.bounds.height + 8 : 0
            menu.popUp(positioning: picked, at: NSPoint(x: 0, y: view.isFlipped ? y : view.bounds.height - y), in: view)
        }
    }

    private func menu(_ items: [MenuButton.MenuItem]) -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        if Words.current.language == "ar" { menu.userInterfaceLayoutDirection = .rightToLeft }
        for item in items {
            if item.title.isEmpty { menu.addItem(.separator()); continue }
            let m = NSMenuItem(title: item.title, action: #selector(choose(_:)), keyEquivalent: "")
            m.target = self
            m.tag = actions.count
            actions.append(item.action)
            m.state = item.on ? .on : .off
            m.image = item.image
            m.subtitle = item.note
            if item.danger { m.attributedTitle = NSAttributedString(string: item.title, attributes: [.foregroundColor: NSColor.systemRed, .font: NSFont.menuFont(ofSize: 0)]) }
            if !item.children.isEmpty { m.submenu = self.menu(item.children) }
            menu.addItem(m)
        }
        return menu
    }

    @objc private func choose(_ item: NSMenuItem) {
        guard actions.indices.contains(item.tag) else { return }
        actions[item.tag]()
    }
}

/// What else a row can do, behind three dots; the row's own press opens it too.
struct RowMenu: View {
    let items: [MenuButton.MenuItem]
    let opener: MenuOpener

    var body: some View {
        SettingIcon(symbol: "ellipsis", label: tr("More")) { opener.open(items) }.background(MenuAnchor(opener: opener))
    }
}

struct MenuAnchor: NSViewRepresentable {
    let opener: MenuOpener
    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        opener.view = v
        return v
    }
    func updateNSView(_ v: NSView, context: Context) { opener.view = v }
}

/// A field as sign-in draws it. Escape leaves it, for the page to take the keyboard back.
struct SettingField: View {
    let placeholder: String
    @Binding var text: String
    var secure = false
    var width: CGFloat = 260
    var focus: FocusState<Bool>.Binding
    var submit: () -> Void = {}
    @Environment(\.settingsLeaveField) private var leave

    var body: some View {
        Group {
            if secure { SecureField(placeholder, text: $text) } else { TextField(placeholder, text: $text) }
        }
        .textFieldStyle(.plain)
        .fieldSide()
        .tint(Theme.ink)
        .font(.system(size: 14))
        .focused(focus)
        .onSubmit(submit)
        .onExitCommand { focus.wrappedValue = false; leave() }
        .padding(.horizontal, 12)
        .frame(minWidth: min(width, 110), idealWidth: width, maxWidth: width).frame(height: 34)
        .preference(key: FieldInRow.self, value: true)
        .background(Theme.fillWell, in: .rect(cornerRadius: Theme.controlRadius))
        .overlay(RoundedRectangle(cornerRadius: Theme.controlRadius).strokeBorder(Theme.ink.opacity(0.12), lineWidth: 0.5))
    }
}

private struct LeaveFieldKey: EnvironmentKey { static let defaultValue: @MainActor () -> Void = {} }
extension EnvironmentValues {
    /// Gives the keyboard back to the page.
    var settingsLeaveField: @MainActor () -> Void {
        get { self[LeaveFieldKey.self] }
        set { self[LeaveFieldKey.self] = newValue }
    }
}

// MARK: A row from the catalogue

struct CatalogRow: View {
    let model: AppModel
    let row: SettingsRow
    @State private var opener = MenuOpener()
    @State private var draft = ""
    @FocusState private var typing: Bool
    @Environment(\.settingsLeaveField) private var leave

    private var value: JSON? { row.get.map { $0(model) } ?? model.setting(row.id) }

    private func put(_ v: JSON) { if let set = row.set { set(model, v) } else { model.change(row.id, v) } }

    var body: some View {
        let title = tr(row.label), desc = row.says?(model) ?? row.desc.map { tr($0) }
        switch row.control {
        case .toggle:
            let on = value?.looseBool ?? false, rests = row.rests(model)
            SettingLine(id: row.id, title: title, desc: desc, press: { if !rests { put(.bool(!on)) } }, step: { if !rests { put(.bool($0 > 0)) } }) {
                WhiteSwitch(on: on) { put(.bool(!on)) }.disabled(rests)
            }
            .opacity(rests ? 0.45 : 1)
            .animation(.easeOut(duration: 0.25), value: rests)
        case .segments(let options):
            let now = options.firstIndex { same($0.value, value) }
            SettingLine(id: row.id, title: title, desc: desc, step: { step(options, now, $0) }) {
                Segments(options: options.enumerated().map { ($0.offset, words($0.element)) }, picked: now) { put(options[$0].value) }
            }
        case .menu(let make):
            let options = make(model)
            let now = options.firstIndex { same($0.value, value) }
            let items = options.enumerated().map { i, o in MenuButton.MenuItem(title: words(o), on: i == now) { put(o.value) } }
            SettingLine(id: row.id, title: title, desc: desc, press: { opener.open(items) }, step: { step(options, now, $0) }) {
                MenuButton(label: now.map { words(options[$0]) } ?? value?.text ?? "", items: items, opener: opener)
            }
        case .slider(let range, let step, let unit):
            let now = min(max(value?.looseDouble ?? range.lowerBound, range.lowerBound), range.upperBound)
            SettingLine(id: row.id, title: title, desc: desc, step: { slide(now + Double($0) * step, range, step) }) {
                SliderControl(value: now, range: range, step: step, text: unit.text(now)) { slide($0, range, step) }
            }
        case .color:
            SettingLine(id: row.id, title: title, desc: desc) {
                ColorPicker("", selection: Binding(
                    get: { Color(css: value?.text ?? "#FFFFFF") },
                    set: { if let hex = $0.hex { put(.string(hex)) } }), supportsOpacity: false)
                    .labelsHidden()
            }
        case .text(let placeholder):
            SettingLine(id: row.id, title: title, desc: desc, press: { typing = true }) {
                SettingField(placeholder: tr(placeholder), text: $draft, focus: $typing, submit: { typing = false; leave() })
            }
            .onAppear { draft = value?.text ?? "" }
            .onChange(of: draft) { _, d in if typing { put(.string(d)) } }
        case .folder(let usual):
            let own = value?.text ?? "", at = own.isEmpty ? usual?() : own
            SettingLine(id: row.id, title: title, desc: [desc, at.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? tr("No folder selected")].compactMap { $0 }.joined(separator: "\n"),
                        press: { choose(from: at) }) {
                HStack(spacing: 8) {
                    if let at { SettingIcon(symbol: "folder", label: tr("Open")) { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: at)]) } }
                    if !own.isEmpty { SettingIcon(symbol: "arrow.counterclockwise", label: usual == nil ? tr("Clear") : tr("Reset to default")) { put("") } }
                    Button(own.isEmpty ? tr("Choose folder") : tr("Change folder")) { choose(from: at) }.buttonStyle(.setting)
                }
                .animation(Motion.quick, value: own.isEmpty)
            }
        case .button(let label, let danger, let run):
            SettingLine(id: row.id, title: title, desc: desc, press: { run(model) }) {
                Button(tr(label)) { run(model) }.buttonStyle(SettingButtonStyle(danger: danger))
            }
        }
    }

    private func choose(from at: String?) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.directoryURL = at.map { URL(filePath: $0, directoryHint: .isDirectory) }
        panel.begin { answer in
            guard answer == .OK, let url = panel.url else { return }
            MainActor.assumeIsolated { put(.string(url.path(percentEncoded: false).withoutEndSlash)) }
        }
    }

    private func words(_ o: SettingsOption) -> String { o.plain ? o.label : tr(o.label) }

    private func same(_ a: JSON, _ b: JSON?) -> Bool {
        if a == b || (a.isNull && b == nil) { return true }
        if let x = a.double, let y = b?.double { return x == y }
        return false
    }

    private func step(_ options: [SettingsOption], _ now: Int?, _ by: Int) {
        let next = min(max((now ?? 0) + by, 0), options.count - 1)
        if next != now { put(options[next].value) }
    }

    private func slide(_ v: Double, _ range: ClosedRange<Double>, _ step: Double) {
        let steps = ((v - range.lowerBound) / step).rounded()
        put(JSON.tidy(min(max(range.lowerBound + steps * step, range.lowerBound), range.upperBound)))
    }
}

extension SettingsUnit {
    @MainActor func text(_ v: Double) -> String {
        switch self {
        case .plain: v.formatted(.number.precision(.fractionLength(0...2)))
        case .percent: "\(Int((v * 100).rounded()))%"
        case .wholePercent: "\(Int(v.rounded()))%"
        case .points: "\(Int(v.rounded())) px"
        case .milliseconds: tr("{ms} ms", ["ms": Int(v.rounded())])
        case .times: "\(v.formatted(.number.precision(.fractionLength(0...2))))×"
        }
    }
}

extension JSON {
    /// A number without the dust sums leave: 0.65, not 0.6500000000000001; and 5, not 5.0.
    static func tidy(_ v: Double) -> JSON {
        let r = (v * 1000).rounded() / 1000
        return r == r.rounded() ? JSON(Int(r)) : .number(String(r))
    }
}

struct SliderControl: View {
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let text: String
    let slide: (Double) -> Void

    var body: some View {
        HStack(spacing: 14) {
            Slider(value: Binding(get: { value }, set: { slide($0) }), in: range)
                .tint(Theme.ink)
                .controlSize(.small)
                .frame(width: 200)
            Text(text).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.ink)
                .frame(width: 48, alignment: .trailing)
        }
    }
}

extension Color {
    /// "#RRGGBB", as settings and the roster store a colour.
    var hex: String? {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        func part(_ v: CGFloat) -> Int { Int((min(max(v, 0), 1) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", part(c.redComponent), part(c.greenComponent), part(c.blueComponent))
    }
}
