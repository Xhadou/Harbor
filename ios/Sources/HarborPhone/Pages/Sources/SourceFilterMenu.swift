import HarborKit
import SwiftUI

/// What narrows the list, and its order: whose sources, then whatever tells them apart.
struct SourceFilterMenu: View {
    @Bindable var finder: SourceFinder
    @Environment(AppModel.self) private var app

    private var state: PickerState { finder.state }
    private var on: Bool { state.drawerAddon != nil || !state.filters.isEmpty || app.sourceSort != .default }

    var body: some View {
        Menu {
            if state.addons.count > 1 {
                Picker(selection: asking { state.drawerAddon } set: { state.drawerAddon = $0 }) {
                    Text(tr("All sources")).tag(String?.none)
                    ForEach(state.addons, id: \.key) { a in Text(verbatim: "\(a.name.isEmpty ? tr("Source") : a.name) (\(a.count))").tag(String?.some(a.key)) }
                } label: { label(tr("Addon"), state.drawerAddon.flatMap { k in state.addons.first { $0.key == k }?.name }) }
            }
            ForEach(state.menus) { m in
                Picker(selection: asking { state.filters[m.key] } set: { state.filters[m.key] = $0 }) {
                    Text(tr("Any")).tag(String?.none)
                    ForEach(m.options, id: \.value) { o in Text(verbatim: "\(PickerWords.choice(m.key, o.value, names: [:])) (\(o.count))").tag(String?.some(o.value)) }
                } label: { label(PickerWords.group(m.key), state.filters[m.key].map { PickerWords.choice(m.key, $0, names: [:]) }) }
            }
            Divider()
            Picker(selection: asking { app.sourceSort } set: { app.change("sourceSort", .string($0.rawValue)) }) {
                ForEach(SourceSort.allCases, id: \.self) { Text(name($0)).tag($0) }
            } label: { label(tr("Sort"), app.sourceSort == .default ? nil : name(app.sourceSort)) }
            if on { Button(tr("Clear filters"), systemImage: "xmark") { clear() } }
            Divider()
            Button(tr("Refresh"), systemImage: "arrow.clockwise") { finder.turn += 1 }.disabled(!finder.desk.done)
        } label: {
            Image(systemName: on ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease").contentTransition(.symbolEffect(.replace))
        }
        .pickerStyle(.menu).accessibilityLabel(tr("Filters")).accessibilityValue(on ? tr("On") : tr("Off"))
    }

    private func label(_ name: String, _ now: String?) -> some View {
        VStack { Text(name); if let now { Text(now) } }
    }

    private func asking<T>(_ get: @escaping () -> T, set: @escaping (T) -> Void) -> Binding<T> {
        Binding { get() } set: { set($0); finder.change(app, asked: true) }
    }

    private func clear() {
        state.drawerAddon = nil; state.filters = [:]
        if app.sourceSort != .default { app.change("sourceSort", .string(SourceSort.default.rawValue)) }
        finder.change(app, asked: true)
    }

    private func name(_ s: SourceSort) -> String {
        switch s {
        case .default: tr("Default order")
        case .sizeDesc: tr("Largest first")
        case .sizeAsc: tr("Smallest first")
        case .seedersDesc: tr("Most seeders")
        }
    }
}
