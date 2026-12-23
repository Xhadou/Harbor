import AppKit
import HarborKit
import SwiftUI

/// Keys for services Harbor asks on the viewer's behalf, sealed in the profile's vault. A profile
/// that isn't the primary uses the primary's until it types, or picks, its own.
struct KeysPart: View {
    let model: AppModel
    let rows: [KeyRow]

    var body: some View {
        SettingLines { ForEach(rows, id: \.field) { KeyLine(model: model, row: $0) } }
    }
}

private struct KeyLine: View {
    let model: AppModel
    let row: KeyRow

    var body: some View {
        let state = model.center.keys[row.field] ?? KeyState(own: true, value: nil, primaryHas: false)
        let other = model.isMain ? nil : model.primary
        SettingLine(id: row.field, title: tr(row.label), desc: row.desc.isEmpty ? nil : tr(row.desc), press: state.own ? { edit() } : nil,
                    step: other == nil ? nil : { use($0 > 0) }) {
            HStack(spacing: 12) {
                Text(state.value == nil ? tr("Not set") : tr("Saved")).font(.system(size: 13)).foregroundStyle(state.value == nil ? Theme.inkSubtle : Theme.inkMuted)
                if let other {
                    Segments(options: [(false, tr("Use {name}'s", ["name": other.name])), (true, tr("Use my own"))], picked: state.own, pick: use)
                }
                if state.own { Button(state.value == nil ? tr("Add key") : tr("Manage")) { edit() }.buttonStyle(.setting) }
            }
        }
    }

    private func use(_ own: Bool) {
        let model = model, field = row.field
        Task { await model.useOwn(field, own) }
    }

    private func edit() {
        let model = model, row = row, now = model.center.keys[row.field]?.value ?? ""
        model.center.ask { close in KeyDialog(model: model, row: row, now: now, close: close) }
    }
}

private struct KeyDialog: View {
    let model: AppModel
    let row: KeyRow
    let now: String
    let close: () -> Void
    @State private var draft = ""
    @State private var shown = false
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DialogText(title: tr(row.label), text: row.desc.isEmpty ? nil : tr(row.desc))
            HStack(spacing: 8) {
                SettingField(placeholder: tr(row.placeholder), text: $draft, secure: !shown, width: 372, focus: $focused, submit: { save(draft) })
                SettingIcon(symbol: shown ? "eye.slash" : "eye", label: shown ? tr("Hide") : tr("Reveal")) { shown.toggle(); focused = true }
            }
            HStack(spacing: 10) {
                if !now.isEmpty { Button(tr("common.remove")) { save("") }.buttonStyle(.settingDanger) }
                else if let page = row.page, let url = URL(string: page.address) { Button(tr(page.words)) { NSWorkspace.shared.open(url) }.buttonStyle(.setting) }
                Spacer()
                Button(tr("common.cancel"), action: close).buttonStyle(.setting).keyboardShortcut(.cancelAction)
                Button(tr("common.save")) { save(draft) }.buttonStyle(.settingMain).disabled(busy || draft == now)
            }
        }
        .frame(width: 420)
        .task { draft = now; focused = true; try? await Task.sleep(for: .milliseconds(120)); focused = true }
    }

    private func save(_ value: String) {
        guard !busy else { return }
        busy = true
        Task {
            let saved = await model.saveKey(row.field, value)
            busy = false
            if saved { close() }
        }
    }
}
