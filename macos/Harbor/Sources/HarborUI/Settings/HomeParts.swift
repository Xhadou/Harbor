import HarborKit
import SwiftUI

/// Settings › Languages › Harbor: the app's own language, each written in itself.
struct AppLanguagePart: View {
    let model: AppModel

    var body: some View {
        SettingLines {
            ForEach(Words.languages) { l in
                let on = model.language == l.code
                SettingLine(id: "language.\(l.code)", title: l.nativeLabel, desc: l.code == "ar" ? "\(tr("Arabic")) · \(tr("Right to left"))" : tr(l.label), press: { model.change("uiLanguage", .string(l.code)) }) {
                    Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.ink).opacity(on ? 1 : 0)
                }
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// A list of languages in the order they are looked for (language-chips.tsx).
struct LanguageListPart: View {
    let model: AppModel
    let field: String
    /// Whether the title's own language can be asked for.
    let original: Bool
    @State private var adding = false
    @State private var held: CarriedLine?

    private var picked: [String] { (model.setting(field)?.array ?? []).compactMap(\.text) }

    var body: some View {
        let list = picked
        VStack(alignment: .leading, spacing: 16) {
            if list.isEmpty {
                Text(tr("No preferred languages selected.")).font(.system(size: 14)).foregroundStyle(Theme.inkMuted).padding(.vertical, 6)
            } else {
                SettingLines {
                    ForEach(Array(list.enumerated()), id: \.element) { i, l in
                        SettingLine(id: "\(field).\(l)", title: name(l), step: { move(i, $0) }) {
                            HStack(spacing: 8) {
                                DragGrip(id: l, order: list, held: $held, reduce: model.reduceMotion) { put(picked.moving($0, to: $1)) }
                                if let f = Flags.language(l) { Text(verbatim: f).font(.system(size: 18)).accessibilityHidden(true) }
                            }
                        } control: {
                            HStack(spacing: 2) {
                                SettingIcon(symbol: "chevron.up", label: tr("Move up")) { move(i, -1) }.disabled(i == 0)
                                SettingIcon(symbol: "chevron.down", label: tr("Move down")) { move(i, 1) }.disabled(i == list.count - 1)
                                SettingIcon(symbol: "xmark", label: tr("Remove {language}", ["language": name(l)]), danger: true) { put(list.filter { $0 != l }) }
                            }
                        }
                        .carried(l, held)
                    }
                }
            }
            Button { adding = true } label: { MenuButtonLabel(text: tr("Add language")) }.buttonStyle(.plain).fixedSize()
                .panelPopover(isPresented: $adding) {
                    PickList(options: ((original ? ["Original"] : []) + settingsLanguages).filter { !list.contains($0) }.map { .init(value: $0, label: name($0), note: nil, mark: Flags.language($0)) },
                             picked: "", logos: false, prompt: tr("Search languages")) { adding = false; put(picked + [$0]) }
                }
        }
        .animation(Motion.quick, value: list)
    }

    private func name(_ l: String) -> String { l == "Original" ? tr("Original") : languageLabel(l, language: model.language) }

    private func move(_ i: Int, _ by: Int) {
        var list = picked
        guard list.indices.contains(i), list.indices.contains(i + by) else { return }
        list.swapAt(i, i + by)
        put(list)
    }

    private func put(_ list: [String]) { model.change(field, .array(list.map(JSON.string))) }
}

/// Settings › Appearance › Home: every row, its place, its name and whether it shows.
struct HomeRowsPart: View {
    let model: AppModel

    var body: some View {
        let look = model.homeArrangement
        let byKey = Dictionary(model.center.homeChoices.map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
        let keys = look.ordered(model.center.homeChoices.map(\.key))
        if keys.isEmpty {
            Text(tr("Nothing to show yet")).font(.system(size: 14)).foregroundStyle(Theme.inkMuted)
        } else {
            SettingLines {
                ForEach(Array(keys.enumerated()), id: \.element) { i, key in
                    if let row = byKey[key] {
                        HomeRowLine(model: model, row: row, name: look.renamed[key], hidden: look.hidden.contains(key), keys: keys, at: i)
                    }
                }
            }
        }
    }
}

private struct HomeRowLine: View {
    let model: AppModel
    let row: HomeChoice
    let name: String?
    let hidden: Bool
    let keys: [String]
    let at: Int
    @State private var opener = MenuOpener()

    var body: some View {
        let items = menu
        SettingLine(id: "row.\(row.key)", title: name ?? row.name, desc: [row.addon, hidden ? tr("Hidden") : nil].compactMap { $0 }.joined(separator: " · "),
                    press: { opener.open(items) }, step: { move($0) }) {
            HStack(spacing: 2) {
                SettingIcon(symbol: "chevron.up", label: tr("Move up")) { move(-1) }.disabled(at == 0)
                SettingIcon(symbol: "chevron.down", label: tr("Move down")) { move(1) }.disabled(at == keys.count - 1)
                SettingIcon(symbol: hidden ? "eye.slash" : "eye", label: hidden ? tr("Show row") : tr("Hide row"), action: hide)
                RowMenu(items: items, opener: opener)
            }
        }
        .opacity(hidden ? 0.55 : 1)
        .animation(Motion.quick, value: hidden)
    }

    private var menu: [MenuButton.MenuItem] {
        let model = model, row = row, now = name ?? row.name
        var items: [MenuButton.MenuItem] = [
            .init(title: tr("Rename")) {
                model.center.ask { close in
                    NameDialog(title: tr("Rename row"), placeholder: row.name, text: now, action: tr("common.save"), go: { typed in
                        let name = typed.trimmingCharacters(in: .whitespaces) == row.name ? "" : typed
                        model.arrangeHome { $0 = HomeArrangement.rename($0, row.key, name) }
                    }, close: close, blankAllowed: true)
                }
            },
            .init(title: hidden ? tr("Show row") : tr("Hide row"), action: hide),
        ]
        if name != nil { items.append(.init(title: tr("Reset")) { model.arrangeHome { $0 = HomeArrangement.rename($0, row.key, "") } }) }
        return items
    }

    private func hide() {
        let key = row.key, on = !hidden
        model.arrangeHome { $0 = HomeArrangement.hide($0, key, on) }
    }

    private func move(_ by: Int) {
        let key = row.key, keys = keys
        model.arrangeHome { $0 = HomeArrangement.move($0, key, by: by, among: keys) }
    }
}

/// What build this is, for a report.
struct AboutPart: View {
    let model: AppModel

    var body: some View {
        SettingLines {
            line("version", tr("Version"), AppModel.version)
            line("build", tr("Build"), Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "–")
            UpdateLine()
            EditionLine(model: model)
            UpdateChannelLines(model: model)
        }
    }

    private func line(_ id: String, _ title: String, _ value: String) -> some View {
        SettingLine(id: id, title: title) {
            Text(value).font(.system(size: 13)).monospacedDigit().foregroundStyle(Theme.inkMuted).textSelection(.enabled)
        }
    }
}
