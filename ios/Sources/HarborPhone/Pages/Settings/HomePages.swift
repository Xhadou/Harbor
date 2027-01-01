import HarborKit
import SwiftUI

/// Home's rows: dragged into their order, hidden, renamed.
struct HomeRowsPage: View {
    @Environment(AppModel.self) private var app
    @State private var ask: Ask?

    var body: some View {
        let look = app.homeArrangement, by = Dictionary(app.center.homeChoices.map { ($0.key, $0) }) { a, _ in a }
        let all = look.ordered(app.center.homeChoices.map(\.key)), keys = all.filter { !System.notOnHome.contains($0) }
        List {
            Section {
                ForEach(keys, id: \.self) { k in if let r = by[k] { line(r, look.renamed[k], look.hidden.contains(k)) } }
                    .onMove { from, to in if !from.contains(to), !from.contains(to - 1) { app.arrangeHome { $0 = Self.moved($0, keys, from, to, among: all) } } }
            } footer: { if !keys.isEmpty { Foot(tr("Tap a row to rename it. Changes show on every device this profile is on.")) } }
            if !keys.isEmpty, look != HomeArrangement(nil) {
                Section { Button { app.center.confirm(tr("Reset"), tr("Every row goes back to its place and its name."), tr("Reset")) { app.arrangeHome { $0 = HomeArrangement.reset($0) } } } label: { Line(tr("Reset"), danger: true) } }
            }
        }
        .overlay { if keys.isEmpty { Nothing(symbol: "square.stack", title: tr("Nothing to show yet")) } }
        .environment(\.editMode, .constant(.active)).settingsList().navigationTitle(tr("Rows")).asks(for: $ask)
    }

    private func line(_ r: HomeChoice, _ name: String?, _ hidden: Bool) -> some View {
        HStack(spacing: 12) {
            Button { rename(r, name) } label: { Line(name ?? r.name, r.addon).opacity(hidden ? 0.45 : 1) }.buttonStyle(.plain).accessibilityHint(tr("Rename"))
            Button { app.arrangeHome { $0 = HomeArrangement.hide($0, r.key, !hidden) } } label: {
                NavigationMark(symbol: hidden ? "eye.slash" : "eye", size: 20).foregroundStyle(hidden ? Theme.inkSubtle : Theme.ink).contentTransition(.symbolEffect(.replace)).dynamicTypeSize(...DynamicTypeSize.xxxLarge).frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.plain).padding(.vertical, -6).accessibilityLabel(hidden ? tr("Show row") : tr("Hide row"))
        }
        .animation(Motion.quick, value: hidden)
    }

    private func rename(_ r: HomeChoice, _ name: String?) {
        let app = app
        ask = Ask(title: tr("Rename row"), hint: r.name, start: name ?? r.name, blank: true) { typed in
            let new = typed.trimmingCharacters(in: .whitespaces)
            app.arrangeHome { $0 = HomeArrangement.rename($0, r.key, new == r.name ? "" : new) }
            return nil
        }
    }

    /// One of the `keys` that are listed, dragged. `all` has those of the Mac's Home too: left out, they would lose their place there.
    static func moved(_ doc: JSON.Object, _ keys: [String], _ from: IndexSet, _ to: Int, among all: [String]) -> JSON.Object {
        guard let at = from.first else { return doc }
        return HomeArrangement.place(doc, keys[at], at: keys[to > at ? to - 1 : to], among: all)
    }
}

/// The languages Home's catalogs are in; none picked is all of them.
struct HomeLanguagesPage: View {
    @Environment(AppModel.self) private var app
    private static let all = [("en", "English"), ("es", "Español"), ("fr", "Français"), ("de", "Deutsch"), ("it", "Italiano"), ("sv", "Svenska"), ("pt", "Português"), ("ru", "Русский"),
                              ("tr", "Türkçe"), ("ar", "العربية"), ("hi", "हिन्दी"), ("ta", "தமிழ்"), ("zh", "中文"), ("ja", "日本語"), ("ko", "한국어")]

    var body: some View {
        let picked = (app.setting("homeLanguages")?.array ?? []).compactMap(\.text)
        List {
            Section {
                ForEach(Self.all, id: \.0) { code, name in
                    Toggle(name, isOn: Binding { picked.contains(code) } set: { on in app.change("homeLanguages", .array((on ? picked + [code] : picked.filter { $0 != code }).map(JSON.string))) })
                }
            } footer: { if let t = SettingsCatalog.homeLanguagesSection.subtitle { Foot(tr(t)) } }
        }
        .settingsList().navigationTitle(tr("Home catalogs"))
    }
}

/// The services Home has a row of each.
struct ServiceRows: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        let stored = app.setting("streaming")?.object
        ForEach(StreamingService.all) { s in Toggle(s.name, isOn: Binding { s.isOn(stored) } set: { _ in app.change("streaming", s.turned(stored)) }) }
    }
}
