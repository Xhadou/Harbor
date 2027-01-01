import HarborKit
import SwiftUI

// The rows of the catalogue, each as the control the system has for it.

struct SectionView: View {
    let section: SettingsSection
    @Environment(AppModel.self) private var app

    var body: some View {
        if section.shown(app) {
            switch section.view {
            case nil: plain { ForEach(section.rows.filter { $0.shown(app) }) { RowView(row: $0).lights($0.id) } }
            case .debridKeys(let rows), .keys(let rows): plain { ForEach(rows, id: \.field) { KeyRowView(row: $0).lights($0.field) } }
            case .choices(let id, let all): plain { ForEach(all, id: \.value) { choice(id, $0) }.lights(id) }
            case .subtitlePreview: Section { LookPreview().listRowInsets(.init()) }
            case .streamingCatalogs: plain { ServiceRows() }
            case .letterboxd: LetterboxdRows()
            case .note("mover"): MoverRows()
            case .note("publicmetadb"): PublicMetaRows()
            case .note(let t): if let t = Tracker.allCases.first(where: { $0.name == t }) { TrackerTop(tracker: t) }
            default: EmptyView()
            }
        }
    }

    private func plain(@ViewBuilder _ rows: () -> some View) -> some View {
        Section { rows() } header: { if let t = section.title { Text(tr(t)) } } footer: { if let t = section.subtitle { Foot(tr(t)) } }
    }

    private func choice(_ id: String, _ c: SettingsChoice) -> some View {
        let on = app.setting(id)?.string == c.value
        return Button { if !on { app.change(id, .string(c.value)) } } label: {
            HStack(spacing: 12) {
                Line(tr(c.label), c.desc.map { tr($0) })
                NavigationMark(symbol: "checkmark", size: 20).font(.body.weight(.semibold)).foregroundStyle(Theme.ink).opacity(on ? 1 : 0).animation(Motion.quick, value: on).accessibilityHidden(true)
            }
        }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct RowView: View {
    private static let pageMarks = [
        "home.rows": "rows",
        "home.services": "catalogs",
        "home.continue": "history",
        "subtitles.sources": "sources",
        "subtitles.look": "textStyle",
        "titles.scores": "awardIcons",
    ]

    let row: SettingsRow
    @Environment(AppModel.self) private var app

    private var now: JSON? { row.get.map { $0(app) } ?? app.setting(row.id) }
    private var desc: String? { row.says?(app) ?? row.desc.flatMap { $0.isEmpty ? nil : tr($0) } }
    private func put(_ v: JSON) { if let set = row.set { set(app, v) } else { app.change(row.id, v) } }

    var body: some View {
        Group {
            switch row.control {
            case .toggle: Toggle(isOn: Binding { now?.looseBool ?? false } set: { put(.bool($0)) }) { Line(tr(row.label), desc) }
            case .segments(let all): picker(all)
            case .menu(let all): picker(all(app))
            case .slider(let range, let step, let unit): SlideRow(title: tr(row.label), value: now?.looseDouble ?? range.lowerBound, range: range, step: step, unit: unit) { put(JSON($0)) }
            case .color: ColorPicker(selection: Binding { Color(css: now?.string ?? "#ffffff") } set: { put(.string($0.css)) }, supportsOpacity: false) { Line(tr(row.label), desc) }
            case .text(let hint): TextRow(title: tr(row.label), hint: tr(hint), value: now?.text ?? "") { put(.string($0)) }
            case .button(let label, let danger, let go): Button { go(app) } label: { Line(tr(label), danger: danger) }
            case .value("order"): NavigationLink(value: Stop.order(row.id)) { Label { Line(tr(row.label), desc) } icon: { NavigationMark(symbol: "arrow.up.arrow.down", size: 22) } }
            case .value("homeLanguages"): NavigationLink(value: Stop.homeLanguages) { Label { Standing(tr(row.label), desc) } icon: { NavigationMark(symbol: "globe", size: 22) } }
            case .value("adult"): AdultRow()
            case .value(let page):
                NavigationLink(value: Stop.page(page)) {
                    Label { Standing(tr(row.label), row.says?(app)) } icon: {
                        NavigationMark(Self.pageMarks[page] ?? "trackers", size: 22, fallback: "square.stack")
                    }
                }
            case .pick(_, let all):
                let at = now?.text ?? ""
                NavigationLink(value: Stop.pick(row.id)) { Standing(tr(row.label), all(app).first { $0.value == at }?.label) }
            case .folder: EmptyView()
            }
        }
        .disabled(row.rests(app))
    }

    private func picker(_ all: [SettingsOption]) -> some View {
        // Another device may have picked what isn't offered here.
        let at = now ?? .null, list = all.contains { $0.value == at } ? all : all + [SettingsOption(value: at, label: at.text ?? tr("Automatic"), plain: true)]
        let menu = Picker(selection: Binding { at } set: { if $0 != at { put($0) } }) {
            ForEach(list, id: \.value) { Text($0.plain ? $0.label : tr($0.label)).tag($0.value) }
        } label: { Line(tr(row.label), desc) }
        return Group { if desc == nil { menu } else { menu.beside(tr(row.label), desc) } }
    }
}

/// Follows the finger at once; what it is let go at is saved.
private struct SlideRow: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    let step: Double
    let unit: SettingsUnit
    let put: (Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack { Text(title).foregroundStyle(Theme.ink); Spacer(minLength: 12); Text(words).foregroundStyle(Theme.inkMuted).monospacedDigit() }.accessibilityHidden(true)
            Slider(value: Binding { min(max(value, range.lowerBound), range.upperBound) } set: { v in
                let next = (v / step).rounded() * step
                if abs(next - value) > step / 2 { put((next * 1000).rounded() / 1000) }
            }, in: range).tint(Theme.ink).accessibilityLabel(title).accessibilityValue(words)
        }
        .padding(.vertical, 2)
    }

    private var words: String { unit == .percent ? "\(Int((value * 100).rounded()))%" : value.formatted(.number.precision(.fractionLength(0...1))) }
}

/// Words that are saved when the typing ends.
private struct TextRow: View {
    let title: String
    let hint: String
    let value: String
    let put: (String) -> Void
    @State private var draft = ""
    @FocusState private var typing: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).foregroundStyle(Theme.ink)
            TextField(hint, text: $draft).fieldSide().foregroundStyle(Theme.inkMuted).focused($typing).submitLabel(.done).accessibilityLabel(title)
        }
        .onAppear { draft = value }
        .onChange(of: typing) { if !typing { save() } }
        .onDisappear(perform: save)
    }

    private func save() { if draft != value { put(draft) } }
}

/// Addons for adults: on only after a few questions about being one.
private struct AdultRow: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if app.flag("showAdultAddons") { Toggle(tr("Show adult addons"), isOn: Binding { true } set: { app.change("showAdultAddons", .bool($0)) }) } else {
            NavigationLink(value: Stop.adult) { Standing(tr("Show adult addons"), tr("Off")) }
        }
    }
}

// MARK: A searched row, lit for a moment

private struct Lit: ViewModifier {
    let id: String
    @State private var way = SettingsWay.shared
    func body(content: Content) -> some View {
        content.listRowBackground(ZStack { Color(uiColor: .secondarySystemGroupedBackground); Theme.ink.opacity(way.found == id ? 0.14 : 0) }.animation(Motion.film, value: way.found)).id(id)
    }
}
extension View { func lights(_ id: String) -> some View { modifier(Lit(id: id)) } }

extension Color {
    /// As a setting keeps it.
    @MainActor var css: String {
        let c = resolve(in: EnvironmentValues())
        return String(format: "#%02x%02x%02x", Int((min(max(c.red, 0), 1) * 255).rounded()), Int((min(max(c.green, 0), 1) * 255).rounded()), Int((min(max(c.blue, 0), 1) * 255).rounded()))
    }
}

// MARK: Keys

/// A service's key: whose, whether it is there, and the way to type it.
struct KeyRowView: View {
    let row: KeyRow
    @Environment(AppModel.self) private var app

    var body: some View {
        let state = app.center.keys[row.field]
        NavigationLink(value: Stop.key(row.field)) { Standing(tr(row.label), state?.value == nil ? tr("Not set") : tr("Saved")) }
    }
}

/// What is typed for a key. Only Save keeps it, and only where the profile uses a key of its own: left without, it is gone.
@MainActor
@Observable
final class KeyDraft {
    let field: String
    var text = ""
    private(set) var busy = false
    private(set) var failed = false
    init(_ field: String) { self.field = field }

    func state(_ app: AppModel) -> KeyState { app.center.keys[field] ?? KeyState(own: true, value: nil, primaryHas: false) }
    /// Back to what is kept.
    func start(_ app: AppModel) { text = state(app).value ?? "" }
    private var tidy: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    func ready(_ app: AppModel) -> Bool { let s = state(app); return s.own && !busy && !tidy.isEmpty && tidy != (s.value ?? "") }

    /// Whether it was kept.
    func save(_ app: AppModel) async -> Bool {
        guard ready(app) else { return false }
        busy = true
        let kept = await app.saveKey(field, tidy)
        busy = false
        withAnimation(Motion.quick) { failed = !kept }
        return kept
    }
}

struct KeyPage: View {
    let row: KeyRow
    @State private var draft: KeyDraft
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var shown = false
    @FocusState private var typing: Bool

    init(row: KeyRow, draft: KeyDraft? = nil) { self.row = row; _draft = State(initialValue: draft ?? KeyDraft(row.field)) }

    var body: some View {
        let state = draft.state(app), help = KeyHelp.of(row.field)
        List {
            if !app.isMain {
                Section { WhosePicker(own: state.own, title: tr(row.label)) { own in Task { await app.useOwn(row.field, own) } } }
            }
            if state.own {
                Section {
                    HStack(spacing: 8) {
                        Group { if shown { TextField(tr(row.placeholder), text: $draft.text) } else { SecureField(tr(row.placeholder), text: $draft.text) } }
                            .textInputAutocapitalization(.never).autocorrectionDisabled().focused($typing).submitLabel(.done).onSubmit(save).fieldSide()
                        Button { shown.toggle(); typing = true } label: { NavigationMark(symbol: shown ? "eye.slash" : "eye", size: 20).foregroundStyle(Theme.inkMuted).contentTransition(.symbolEffect(.replace)).frame(width: 44, height: 44).contentShape(.rect) }
                            .buttonStyle(.plain).padding(.vertical, -8).accessibilityLabel(shown ? tr("Hide") : tr("Reveal"))
                    }
                } footer: {
                    if draft.failed { Text(tr("Couldn't save the change. Try again.")).foregroundStyle(Theme.danger) } else if let help { Text(help.words).foregroundStyle(Theme.inkMuted) } else if !row.desc.isEmpty { Foot(tr(row.desc)) }
                }
                Section {
                    if let g = help?.guide { NavigationLink(value: Stop.guide(row.field)) { Text(tr(g.title)) } }
                    else if let page = row.page { WebRow(title: tr(page.words), page: page.address) } else if let help { WebRow(title: help.site, page: help.address) }
                }
                if state.value != nil { Section { WorkRow(title: tr(row.clear), danger: true) { draft.text = ""; _ = await app.saveKey(row.field, "") } } }
            }
        }
        .settingsList().navigationTitle(tr(row.label))
        .toolbar {
            if state.own { ToolbarItem(placement: .confirmationAction) { Button(tr("common.save"), role: .confirm, action: save).disabled(!draft.ready(app)) } }
        }
        .onChange(of: state, initial: true) { draft.start(app) }
    }

    private func save() { Task { if await draft.save(app) { dismiss() } } }
}

extension KeyGuide {
    /// The phone's own words for a step: a finger taps, and a key typed here is kept by Save alone.
    static let onPhone = [
        "Use the button below. If you are not signed in yet TMDB says you do not have permission, which is normal. Click the link in that message to sign in.":
            trKey("Use the button below. If you are not signed in yet TMDB says you do not have permission, which is normal. Tap the link in that message to sign in."),
        "Already have a TMDB login? Sign in and skip ahead. Otherwise press Register and fill in a username, password and email.":
            trKey("Already have a TMDB login? Sign in and skip ahead. Otherwise tap Register and fill in a username, password and email."),
        "Click Activate in the email":
            trKey("Tap Activate in the email"),
        "Open the email TMDB sent to the address you registered with and press the activate button inside it. Check spam if it has not arrived.":
            trKey("Open the email TMDB sent to the address you registered with and tap the activate button inside it. Check spam if it has not arrived."),
        "Back on TMDB, click your avatar in the top right and choose Settings from the menu.":
            trKey("Back on TMDB, tap your avatar in the top right and choose Settings from the menu."),
        "The settings page has a list down the left. Click API near the bottom.":
            trKey("The settings page has a list down the left. Tap API near the bottom."),
        "This is the part people get stuck on. None of it is checked and nothing is billed. Give the app any name, any URL, pick a type of use, and write a sentence for the summary. The contact fields can be anything real enough to look sensible. Tick the agreement and press Subscribe.":
            trKey("This is the part people get stuck on. None of it is checked and nothing is billed. Give the app any name, any URL, pick a type of use, and write a sentence for the summary. The contact fields can be anything real enough to look sensible. Tick the agreement and tap Subscribe."),
        "Go to thetvdb.com/api-information and scroll to the bottom, past the pricing table. Press the green Get Started button.":
            trKey("Go to thetvdb.com/api-information and scroll to the bottom, past the pricing table. Tap the green Get Started button."),
        "Press Submit":
            trKey("Tap Submit"),
        "Hit the green Submit button at the bottom of the form.":
            trKey("Tap the green Submit button at the bottom of the form."),
        "Back on the API page, scroll to the bottom. Copy the value under API Key and paste it into Loaf. Loaf saves it on its own.":
            trKey("Back on the API page, scroll to the bottom. Copy the value under API Key, paste it into Loaf and press Save."),
    ]
}

/// How to get a key, step by step.
struct GuidePage: View {
    let guide: KeyGuide

    var body: some View {
        List {
            Section {
                ForEach(Array(guide.steps.enumerated()), id: \.offset) { n, s in
                    HStack(alignment: .firstTextBaseline, spacing: 14) {
                        Text(verbatim: "\(n + 1)").font(.headline.monospacedDigit()).foregroundStyle(Theme.inkMuted).frame(minWidth: 22)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(tr(KeyGuide.onPhone[s.title] ?? s.title)).font(.headline)
                            Text(tr(KeyGuide.onPhone[s.body] ?? s.body)).font(.subheadline).foregroundStyle(Theme.inkMuted)
                            if let n = s.note { Text(tr(n)).font(.footnote).foregroundStyle(Theme.inkMuted) }
                        }
                    }
                    .padding(.vertical, 4).accessibilityElement(children: .combine)
                }
            } footer: { Foot(tr(guide.about)) }
        }
        .settingsList().navigationTitle(tr(guide.title))
        // The first step speaks of the button below.
        .safeAreaBar(edge: .bottom) { MainButton(tr(guide.open), symbol: "arrow.up.forward") { if let u = URL(string: guide.address) { System.open(u) } }.accessibilityAddTraits(.isLink).padding(.horizontal, 20).padding(.vertical, 8) }
    }
}

// MARK: Subtitles

/// How the words will look, over something like a film.
struct LookPreview: View {
    @Environment(AppModel.self) private var app
    @State private var width: CGFloat = 0

    var body: some View {
        // As they stand on a phone held sideways, a little larger: whole they would be too small to judge.
        let look = SubtitleLook(settings: app.settings), one = width * 9 / 16 / 720 * 1.5
        LinearGradient(colors: [Color(white: 0.42), Color(white: 0.2), Color(white: 0.06)], startPoint: .topTrailing, endPoint: .bottomLeading)
            .overlay(alignment: look.alignX == "left" ? .bottomLeading : look.alignX == "right" ? .bottomTrailing : .bottom) {
                SubtitleWords(text: tr("This is how your subtitles will look."), look: look, one: one).padding(.horizontal, 14).padding(.bottom, 8 + look.marginY * one)
            }
            .aspectRatio(16 / 9, contentMode: .fit).clipped()
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .animation(Motion.quick, value: look).accessibilityElement().accessibilityLabel(tr("This is how your subtitles will look."))
    }
}

// MARK: Languages

/// Languages in the order they are looked for: dragged, taken out, added.
struct OrderPage: View {
    let row: SettingsRow
    @Environment(AppModel.self) private var app
    @State private var adding = false

    private var list: [String] { (app.setting(row.id)?.array ?? []).compactMap(\.text) }
    private func put(_ l: [String]) { app.change(row.id, .array(l.map(JSON.string))) }

    var body: some View {
        List {
            Section {
                ForEach(list, id: \.self) { l in Text(SettingsCatalog.languageName(l, app)) }
                    .onMove { from, to in var l = list; l.move(fromOffsets: from, toOffset: to); put(l) }
                    .onDelete { at in var l = list; l.remove(atOffsets: at); put(l) }
                Button { adding = true } label: { Label { Text(tr("Add language")) } icon: { NavigationMark("addCircle", size: 21, fallback: "plus") }.frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect) }
            } footer: { if list.count > 1 { Foot(tr("The first one that is there is used.")) } }
        }
        .environment(\.editMode, .constant(.active)).settingsList().navigationTitle(tr(row.label))
        .sheet(isPresented: $adding) {
            NavigationStack {
                PickList(title: tr("Add language"), options: options, picked: nil) { put(list + [$0]); adding = false }
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { adding = false } } }
            }
            .environment(app)
        }
    }

    private var options: [PickPill<String>.Option] {
        ((SettingsCatalog.ordersOriginal.contains(row.id) ? ["Original"] : []) + settingsLanguages).filter { !list.contains($0) }.map { .init(value: $0, label: SettingsCatalog.languageName($0, app), mark: Flags.language($0)) }
    }
}

/// One of a long list, with a field to look in it by.
struct PickList: View {
    let title: String
    let options: [PickPill<String>.Option]
    let picked: String?
    let pick: (String) -> Void
    @State private var query = ""

    var body: some View {
        let shown = query.isEmpty ? options : options.filter { $0.label.localizedStandardContains(query) || $0.value.localizedStandardContains(query) }
        List(shown) { o in
            Button { pick(o.value) } label: {
                HStack(spacing: 12) {
                    if let m = o.mark { Text(m).accessibilityHidden(true) }
                    Line(o.label, o.note)
                    if o.value == picked { NavigationMark(symbol: "checkmark", size: 20).font(.body.weight(.semibold)).accessibilityHidden(true) }
                }
            }
            .accessibilityAddTraits(o.value == picked ? .isSelected : [])
        }
        .overlay { if shown.isEmpty { Unfound(query: query) } }
        .settingsList().navigationTitle(title).searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: tr("Search"))
    }
}

/// A row's own long list, as a page.
struct PickPage: View {
    let row: SettingsRow
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if case .pick(_, let all) = row.control {
            PickList(title: tr(row.label), options: all(app), picked: (row.get.map { $0(app) } ?? app.setting(row.id))?.text ?? "") { v in
                if let set = row.set { set(app, .string(v)) } else { app.change(row.id, .string(v)) }
                dismiss()
            }
        }
    }
}
