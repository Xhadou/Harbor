import AppKit
import HarborKit
import SwiftUI

// The pieces every Settings page is made of: rows on the canvas with a hairline between them, white
// switches, Harbor's own menus. Rows tell `SettingsKeys` where they are, so the arrow keys can move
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
        let order = rows.sorted { ($0.value.frame.minY.rounded(), $0.value.frame.minX) < ($1.value.frame.minY.rounded(), $1.value.frame.minX) }.map(\.key)
        guard !order.isEmpty else { return }
        guard let now = lit, let to = next(now, by) else {
            lit = by > 0 ? order.first : order.last
            SoundDesk.shared.play(.step)
            return
        }
        if to != lit { SoundDesk.shared.play(.step) }
        lit = to
    }

    /// The rows as high up as this one, left to right: more than itself where they stand side by side.
    private func beside(_ id: String?) -> [String] {
        guard let y = id.flatMap({ rows[$0] })?.frame.minY else { return [] }
        return rows.filter { abs($0.value.frame.minY - y) < 1 }.sorted { $0.value.frame.minX < $1.value.frame.minX }.map(\.key)
    }

    /// The nearest above or below, in the same column where rows stand side by side; itself at the end.
    private func next(_ now: String, _ by: Int) -> String? {
        guard let at = rows[now]?.frame else { return nil }
        let ahead = rows.filter { by > 0 ? $0.value.frame.minY > at.minY + 1 : $0.value.frame.minY < at.minY - 1 }
        return ahead.min { a, b in
            let (x, y) = (a.value.frame, b.value.frame)
            return (abs(x.minY - at.minY).rounded(), abs(x.minX - at.minX)) < (abs(y.minY - at.minY).rounded(), abs(y.minX - at.minX))
        }?.key ?? now
    }

    /// To the one beside it; `by` counts in the direction read.
    func aside(_ by: Int, leftToRight: Bool) {
        let line = beside(lit)
        guard let now = lit.flatMap(line.firstIndex), case let to = now + (leftToRight ? by : -by), line.indices.contains(to) else { return }
        SoundDesk.shared.play(.step)
        lit = line[to]
    }

    func press() { SoundDesk.shared.play(.open); lit.flatMap { rows[$0] }?.press?() }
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
    /// One of the lines under another.
    var quiet = false
    /// The least the words keep beside the control, where not what every row does.
    var words: CGFloat?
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
        LineLayout(words: words ?? (Lead.self == EmptyView.self ? 190 : 250)) {
            HStack(spacing: 14) {
                lead
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: quiet ? 14 : 15, weight: quiet ? .regular : .medium)).foregroundStyle(danger ? Theme.danger : quiet ? Theme.inkMuted : Theme.ink)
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
        .onTapGesture { if let press { SoundDesk.shared.play(.open); press() } }
        .onHover { hovered = $0; if $0, press != nil { SoundDesk.shared.play(.hover) } }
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

struct FieldInRow: PreferenceKey {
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
                .accessibilityAddTraits(on ? .isSelected : [])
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
    /// As wide as its place.
    var wide = false
    @Environment(\.isEnabled) private var enabled
    @Environment(\.keyLit) private var lit
    @State private var over = false

    func makeBody(configuration: Configuration) -> some View {
        let hovered = over || lit
        configuration.label
            .font(.system(size: 13, weight: .semibold))
            .lineLimit(1)
            .foregroundStyle(main ? Theme.canvas : danger ? Theme.danger : Theme.ink)
            .padding(.horizontal, 16).frame(maxWidth: wide ? .infinity : nil).frame(height: 34)
            .background(main ? Theme.ink.opacity(hovered ? 0.88 : 1) : Theme.ink.opacity(hovered ? 0.13 : 0.08), in: .rect(cornerRadius: 10))
            .opacity(enabled ? configuration.isPressed ? 0.75 : 1 : 0.45)
            .fixedSize(horizontal: !wide, vertical: true)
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

/// A button that says what is picked, with the rest in a menu under it; `opener` opens it from the keyboard.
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
        /// In a small box after the title.
        var tag: String?
        /// A menu inside this one.
        var children: [MenuItem] = []
        var action: () -> Void = {}

        static var line: MenuItem { MenuItem(title: "") }
    }

    var body: some View {
        Button { opener.open(items) } label: { MenuButtonLabel(text: label) }
            .buttonStyle(.plain)
            .fixedSize()
            .background(MenuAnchor(opener: opener))
    }
}

struct MenuButtonLabel: View {
    let text: String

    var body: some View {
        HStack(spacing: 8) {
            Text(text).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.inkMuted)
        }
        .foregroundStyle(Theme.ink)
        .padding(.horizontal, 14).frame(height: 34)
        .background(Theme.ink.opacity(0.08), in: .rect(cornerRadius: 10))
        .contentShape(Rectangle())
    }
}

/// Opens a menu written as a list, under the view its anchor stands behind.
@MainActor
final class MenuOpener {
    fileprivate(set) weak var view: NSView?
    private weak var panel: Panel?

    func open(_ items: [MenuButton.MenuItem]) { open { MenuItems(items: items) } }

    func open<Rows: View>(widest: CGFloat = 320, @ViewBuilder _ rows: () -> Rows) {
        let rows = AnyView(rows())
        guard let view, let desk = PanelDesk.of(view.window) else { return }
        var last = view.placeInWindow ?? .zero
        let p = Panel(.menu, from: { [weak view] in last = view?.placeInWindow ?? last; return .under(last) }) { rows }
        p.minWidth = min(last.width, widest)
        panel = p
        desk.show(p)
    }

    /// What it stood under has gone.
    fileprivate func left(_ window: NSWindow) { if let panel { PanelDesk.of(window)?.close(panel) } }
}

private struct MenuItems: View {
    let items: [MenuButton.MenuItem]

    var body: some View {
        ForEach(items.indices, id: \.self) { i in
            let m = items[i]
            if m.title.isEmpty { PanelRule() } else if m.children.isEmpty {
                MenuRow(end: m.on ? .tick : .nothing, danger: m.danger, press: { _ in m.action() }) { MenuItemLabel(item: m) }
            } else {
                PanelMenu(title: m.title) { MenuItems(items: m.children) } label: { MenuItemLabel(item: m) }
            }
        }
    }
}

private struct MenuItemLabel: View {
    let item: MenuButton.MenuItem

    var body: some View {
        SpokenLabel(title: item.title, shown: HStack(spacing: 11) {
            if let i = item.image {
                Image(nsImage: i).renderingMode(i.isTemplate ? .template : .original).foregroundStyle(item.danger ? Theme.danger : Theme.inkSubtle).frame(width: 18)
            }
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 8) {
                    Text(item.title)
                    if let t = item.tag { EpisodeTag(t) }
                }
                if let n = item.note, !n.isEmpty { Text(n).font(.system(size: 11.5)).foregroundStyle(Theme.inkSubtle) }
            }
        })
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

    final class Spot: NSView {
        weak var opener: MenuOpener?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewWillMove(toWindow new: NSWindow?) {
            super.viewWillMove(toWindow: new)
            if new == nil, let window { opener?.left(window) }
        }
    }

    func makeNSView(context: Context) -> Spot { let v = Spot(); updateNSView(v, context: context); return v }
    func updateNSView(_ v: Spot, context: Context) { v.opener = opener; opener.view = v }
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
            let items = options.enumerated().map { i, o in MenuButton.MenuItem(title: words(o), on: i == now, tag: o.tag) { put(o.value) } }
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
            // Gone, or closed to the app: said here, since nothing else would tell why no subtitle comes.
            let closed = row.id == "localSubtitleFolder" && !own.isEmpty && (try? FileManager.default.contentsOfDirectory(atPath: own)) == nil
            SettingLine(id: row.id, title: title, desc: [desc, at.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? tr("No folder selected"),
                                                         closed ? tr("Harbor can't read this folder, so no subtitles load from it. Choose it again or pick another folder.") : nil].compactMap { $0 }.joined(separator: "\n"),
                        danger: closed, press: { choose(from: at) }) {
                HStack(spacing: 8) {
                    if let at { SettingIcon(symbol: "folder", label: tr("Open")) { NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: at)]) } }
                    if !own.isEmpty { SettingIcon(symbol: "arrow.counterclockwise", label: usual == nil ? tr("Clear") : tr("Reset to default")) { put("") } }
                    Button(own.isEmpty ? tr("Choose folder") : tr("Change folder")) { choose(from: at) }.buttonStyle(.setting)
                }
                .animation(Motion.quick, value: own.isEmpty)
            }
        case .value(let words):
            SettingLine(id: row.id, title: title, desc: desc) { Text(tr(words)).font(.system(size: 13)).foregroundStyle(Theme.inkMuted) }
        case .pick(let prompt, let make):
            PickRow(id: row.id, title: title, desc: desc, prompt: tr(prompt), options: make(model), now: value?.text ?? "") { put(.string($0)) }
        case .button(let label, let danger, let run):
            let rests = row.rests(model)
            SettingLine(id: row.id, title: title, desc: desc, press: rests ? nil : { run(model) }) {
                Button(tr(label)) { run(model) }.buttonStyle(SettingButtonStyle(danger: danger)).disabled(rests)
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

/// One of a long list, with a field to look in it by.
private struct PickRow: View {
    let id: String
    let title: String
    let desc: String?
    let prompt: String
    let options: [PickPill<String>.Option]
    let now: String
    let pick: (String) -> Void
    @State private var open = false

    var body: some View {
        let here = options.first { $0.value == now }
        SettingLine(id: id, title: title, desc: desc, press: { open = true }) {
            Button { open = true } label: { MenuButtonLabel(text: [here?.mark, here?.label ?? now].compactMap { $0 }.joined(separator: "  ")) }.buttonStyle(.plain).fixedSize()
                .panelPopover(isPresented: $open) { PickList(options: options, picked: now, logos: false, prompt: prompt) { open = false; pick($0) } }
        }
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
