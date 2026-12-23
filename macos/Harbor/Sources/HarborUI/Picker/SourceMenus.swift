import HarborKit
import SwiftUI

// What stands over the List: whose sources it shows, a menu for whatever tells them apart, the order and the
// viewer's own filters (stremio-layout.tsx, facet-menu-row.tsx, source-sort-menu.tsx).

/// Whose sources: every addon's, or one's, with how many each gave.
struct SourceAddonMenu: View {
    let model: AppModel
    let state: PickerState
    let change: (Bool) -> Void
    @State private var opener = MenuOpener()
    @State private var over = false

    var body: some View {
        let one = state.drawerAddon.flatMap { key in state.addons.first { $0.key == key } }
        Color.clear.spot("addons", press: open) { _, lit in
            HStack(spacing: 12) {
                mark(one)
                Text(one.map(name) ?? tr("All")).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkMuted)
            }
            .padding(.horizontal, 16).padding(.vertical, 11)
            .background(Theme.elevated.opacity(over || lit ? 1 : 0.6), in: .rect(cornerRadius: 16))
            .contentShape(Rectangle())
            .animation(.easeOut(duration: 0.15), value: over || lit)
        }
        .background(MenuAnchor(opener: opener))
        .onHover { over = $0 }
        .onTapGesture(perform: open)
        .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }

    private func name(_ a: SourceTable.AddonCount) -> String { a.name.isEmpty ? tr("Source") : a.name }

    private func open() {
        opener.open(widest: 900) {
            row(nil, tr("All sources"), state.all.count)
            ForEach(state.addons) { a in row(a, name(a), a.count) }
        }
    }

    private func row(_ a: SourceTable.AddonCount?, _ label: String, _ n: Int) -> some View {
        MenuRow(end: state.drawerAddon == a?.key ? .tick : .nothing, press: { _ in state.drawerAddon = a?.key; change(true) }) {
            CountedLabel(label: label, count: n) { mark(a) }
        }
    }

    private func mark(_ a: SourceTable.AddonCount?) -> some View {
        ZStack {
            Circle().fill(Theme.fillWell)
            if let a { SourceAddonMark(logo: a.key.isEmpty ? nil : state.logo(of: a), name: name(a)) } else {
                Image(systemName: "square.grid.2x2").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.inkMuted)
            }
        }
        .frame(width: 32, height: 32).clipShape(.circle)
    }
}

/// An addon's logo in a circle, or its first letter.
struct SourceAddonMark: View {
    let logo: String?
    let name: String

    var body: some View {
        GeometryReader { g in
            ZStack {
                Text(name.trimmingCharacters(in: .whitespaces).prefix(1).uppercased()).font(.system(size: g.size.width * 0.38, weight: .bold)).foregroundStyle(Theme.inkMuted)
                if let logo { RemoteImage(logo, width: 36, height: 36) }
            }
            .frame(width: g.size.width, height: g.size.height)
        }
    }
}

/// A menu's line with how many it stands for at its end.
private struct CountedLabel<Mark: View>: View {
    let label: String
    let count: Int
    @ViewBuilder let mark: Mark

    var body: some View {
        SpokenLabel(title: label, shown: HStack(spacing: 11) {
            mark
            Text(label).lineLimit(1)
            Spacer(minLength: 18)
            Text("\(count)").font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkSubtle)
        })
    }
}

/// The order of the sources, remembered for both layouts that have it.
struct SourceSortMenu: View {
    let model: AppModel
    /// After it was stored.
    var change: () -> Void = {}
    @State private var opener = MenuOpener()

    var body: some View {
        let now = model.sourceSort
        Button(action: open) { Label(now == .default ? tr("Sort") : Self.name(now), systemImage: "arrow.up.arrow.down").labelStyle(.titleAndIcon) }
            .buttonStyle(PillButton(on: now != .default)).background(MenuAnchor(opener: opener))
            .accessibilityLabel(tr("Sort sources: {value}", ["value": Self.name(now)]))
            .spot("sort", radius: 19, press: open)
    }

    private func open() {
        let now = model.sourceSort
        opener.open(SourceSort.allCases.map { s in
            .init(title: Self.name(s), on: s == now) { withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { model.change("sourceSort", .string(s.rawValue)) }; change() }
        })
    }

    private static func name(_ s: SourceSort) -> String {
        switch s {
        case .default: tr("Default order")
        case .sizeDesc: tr("Largest first")
        case .sizeAsc: tr("Smallest first")
        case .seedersDesc: tr("Most seeders")
        }
    }
}

/// The menus over the List, folded behind a button until asked for or while one of them does something.
struct SourceMenus: View {
    let model: AppModel
    let state: PickerState
    let change: (Bool) -> Void
    /// The saved filters weigh on how the sources are ranked.
    let rank: () -> Void

    var body: some View {
        let narrowed = state.narrowed(model), open = narrowed || state.filtersOpen
        HStack(alignment: .top, spacing: 12) {
            if open { row.frame(maxWidth: .infinity, alignment: .leading).transition(.opacity) }
            Button(action: fold) { Label(tr("Filters"), systemImage: "slider.horizontal.3").labelStyle(.titleAndIcon) }
                .buttonStyle(PillButton()).disabled(narrowed).opacity(narrowed ? 0.5 : 1)
                .accessibilityValue(open ? tr("On") : tr("Off"))
                .fixedSize()
                .spot("fold", on: !narrowed, radius: 19, press: fold)
        }
        .frame(maxWidth: .infinity, alignment: .trailing)
    }

    private func fold() { withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { state.filtersOpen.toggle() } }

    private var row: some View {
        let saved = CustomStreamFilters.saved(model.settings), active = CustomStreamFilters.active(model.settings)?.id
        return Flow(spacing: 6) {
            SourceSortMenu(model: model) { change(true) }
            ForEach(state.menus) { FacetMenu(state: state, menu: $0, change: change) }
            if !state.menus.isEmpty || !saved.isEmpty { Rectangle().fill(Theme.edge).frame(width: 1, height: 16).padding(.horizontal, 4) }
            ForEach(saved, id: \.id) { f in
                FilterChip(filter: f, on: f.id == active, press: { CustomStreamFilters.isEmpty(f) ? edit(f.id) : pick(f.id == active ? nil : f.id) }, edit: { edit(f.id) }).transition(.opacity)
            }
            let new = { edit(UUID().uuidString.lowercased()) }, words = saved.isEmpty ? tr("Create a custom filter") : tr("New filter")
            Button(action: new) { HStack(spacing: 5) { Image(systemName: "plus").imageScale(.small).fontWeight(.bold); if saved.isEmpty { Text(tr("Filter")) } } }
                .buttonStyle(PillButton()).help(words).accessibilityLabel(words).spot("newFilter", radius: 19, press: new)
            if !state.filters.isEmpty || active != nil {
                let reset = { state.filters = [:]; if active != nil { pick(nil) } else { change(true) } }
                Button(action: reset) { Text(tr("Reset")).font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 8).frame(height: 30).contentShape(Rectangle()) }
                    .buttonStyle(.plain).foregroundStyle(Theme.inkMuted).spot("reset", radius: 13, press: reset).transition(.opacity)
            }
        }
    }

    private func pick(_ id: String?) {
        withAnimation(Motion.pick(Motion.quick, reduce: model.reduceMotion)) { model.change(CustomStreamFilters.activeField, id.map(JSON.string) ?? .null) }
        rank()
    }

    private func edit(_ id: String) {
        model.desk.ask { close in FilterSheet(model: model, id: id) { close(); rank() } }
    }
}

/// One thing that tells the sources apart, and what can be chosen of it.
private struct FacetMenu: View {
    let state: PickerState
    let menu: SourceTable.Menu
    let change: (Bool) -> Void
    @State private var opener = MenuOpener()

    var body: some View {
        let chosen = state.filters[menu.key].map(word)
        Button(action: open) { HStack(spacing: 6) { Text(chosen ?? name); Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).opacity(0.6) } }
            .buttonStyle(PillButton(on: chosen != nil)).background(MenuAnchor(opener: opener))
            .accessibilityLabel(tr("{facet} filter: {value}", ["facet": name, "value": chosen ?? tr("All")]))
            .spot("menu:\(menu.key.rawValue)", radius: 19, press: open)
    }

    private func open() {
        opener.open {
            row(nil, tr("All"), menu.total)
            ForEach(menu.options, id: \.value) { o in row(o.value, word(o.value), o.count) }
        }
    }

    private func row(_ value: String?, _ label: String, _ n: Int) -> some View {
        MenuRow(end: state.filters[menu.key] == value ? .tick : .nothing, press: { _ in state.filters[menu.key] = value; change(true) }) { CountedLabel(label: label, count: n) { EmptyView() } }
    }

    private func word(_ v: String) -> String { PickerWords.choice(menu.key, v, names: [:]) }

    private var name: String {
        switch menu.key {
        case .codec: tr("Codec")
        case .audio: tr("Audio")
        default: PickerWords.group(menu.key)
        }
    }
}

/// A filter of the viewer's own: pressed, it is in use or no more; its pencil changes it.
private struct FilterChip: View {
    let filter: CustomStreamFilter
    let on: Bool
    let press: () -> Void
    let edit: () -> Void
    @State private var over = false

    var body: some View {
        let name = filter.name.isEmpty ? tr("Untitled filter") : filter.name, words = StreamFiltersPart.summary(filter)
        HStack(spacing: 0) {
            Button(action: press) { Text(name).lineLimit(1).frame(maxWidth: 180).fixedSize().padding(.leading, 14).padding(.trailing, 4).frame(height: 30).contentShape(Rectangle()) }
                .help(words.isEmpty ? tr("Any") : words).accessibilityAddTraits(on ? .isSelected : [])
                .spot("filter:\(filter.id)", radius: 19, press: press)
            Button(action: edit) { Image(systemName: "pencil").font(.system(size: 11.5, weight: .semibold)).opacity(0.65).frame(width: 28, height: 30).contentShape(Rectangle()) }
                .accessibilityLabel(tr("Edit {name}", ["name": name]))
                .spot("pencil:\(filter.id)", radius: 14, press: edit)
        }
        .buttonStyle(.plain).font(.system(size: 13, weight: .medium))
        .foregroundStyle(on ? .black : Theme.ink)
        .background(on ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(over ? Theme.fillHover : Theme.fill), in: .capsule)
        .onHover { over = $0 }
        .animation(Motion.quick, value: on).animation(Motion.quick, value: over)
    }
}

/// A filter made or changed without leaving the sources (filter-builder.tsx).
private struct FilterSheet: View {
    let model: AppModel
    let id: String
    let done: () -> Void
    @State private var height: CGFloat = 400

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                Text(model.streamFilter(id) == nil ? tr("New filter") : tr("Edit filter")).font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.ink)
                Spacer()
                SettingIcon(symbol: "xmark", label: tr("Close"), action: done).keyboardShortcut(.cancelAction)
            }
            ScrollView(.vertical) {
                StreamFilterEditorPart(model: model, id: id, done: done).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: height)
        }
        .frame(maxWidth: 640)
    }
}

/// Which filter weighs on the list, or that nothing fits it (play-picker.tsx ActiveFilterHint).
struct ActiveFilterNote: View {
    let model: AppModel
    let fellBack: Bool
    let rank: () -> Void

    var body: some View {
        if let f = CustomStreamFilters.active(model.settings) {
            let name = f.name.isEmpty ? tr("Untitled filter") : f.name, manage = { model.openSettings(page: "streamFilters") }
            let clear = { withAnimation(Motion.quick) { model.change(CustomStreamFilters.activeField, .null) }; rank() }
            HStack(spacing: 10) {
                Image(systemName: "line.3.horizontal.decrease").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.inkSubtle)
                Text(fellBack ? "\(tr("No streams match")) \(name). \(tr("Showing all sources."))" : "\(tr("Preferring")) \(name)")
                    .font(.system(size: 13, weight: fellBack ? .semibold : .regular)).foregroundStyle(fellBack ? Theme.ink : Theme.inkMuted).lineLimit(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if model.canOpenSettings { Button(tr("Manage"), action: manage).buttonStyle(.setting).spot("manage", radius: 13, press: manage) }
                SettingIcon(symbol: "xmark", label: tr("Clear filter"), action: clear).spot("unprefer", radius: 13, press: clear)
            }
            .padding(.leading, 18).padding(.trailing, 10).padding(.vertical, 8)
            .background(Theme.elevated.opacity(fellBack ? 1 : 0.6), in: .rect(cornerRadius: 14))
            .transition(.opacity)
        }
    }
}
