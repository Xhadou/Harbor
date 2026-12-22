import HarborKit
import SwiftUI

/// The sidebar while Settings is open: a search field over the pages. Typing lists the pages and
/// then the rows that match; Return opens the first, Escape clears it.
struct SettingsSidebar: View {
    let model: AppModel
    @FocusState private var searching: Bool
    @State private var hits: [SettingsCatalog.Hit] = []
    @State private var index: SettingsSearch?

    private var center: SettingsCenter { model.center }
    private static let tint = Color(.sRGB, red: 86 / 255, green: 107 / 255, blue: 118 / 255)

    var body: some View {
        @Bindable var center = model.center
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkMuted)
                TextField(tr("Search settings"), text: $center.query)
                    .textFieldStyle(.plain).fieldSide().font(.system(size: 13)).focused($searching)
                    .onSubmit(openFirst)
                    .onExitCommand { if center.query.isEmpty { model.closeSettings() } else { center.query = "" }; searching = false }
                if !center.query.isEmpty {
                    Button { center.query = "" } label: {
                        Image(systemName: "xmark.circle.fill").font(.system(size: 12)).foregroundStyle(Theme.inkSubtle)
                    }
                    .buttonStyle(.plain).accessibilityLabel(tr("Clear"))
                }
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(Theme.fillWell, in: .capsule)
            .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 8)

            List(selection: Binding<String?>(get: { center.query.isEmpty ? center.page : nil }, set: pick)) {
                if center.query.isEmpty {
                    Section {
                        ForEach(SettingsCatalog.pages.filter { !$0.more }) { row($0) }
                        if center.showMore { ForEach(SettingsCatalog.pages.filter(\.more)) { row($0) } }
                    }
                    Section {
                        Label { Text(center.showMore ? tr("Fewer settings") : tr("More settings")) } icon: {
                            Image(systemName: "ellipsis.circle").foregroundStyle(Self.tint)
                        }
                        .quietSelection()
                        .tag("more")
                    }
                } else {
                    results
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
        }
        .background { Button("") { searching = true }.keyboardShortcut("f", modifiers: .command).opacity(0).accessibilityHidden(true) }
        .task(id: model.language) {
            hits = SettingsCatalog.hits
            index = SettingsCatalog.search(hits)
        }
    }

    private func row(_ p: SettingsPage) -> some View {
        Label { Text(tr(p.label)) } icon: { Image(systemName: p.symbol).foregroundStyle(Self.tint) }.quietSelection().tag(p.id)
    }

    // MARK: Search

    private var pages: [SettingsPage] {
        let q = center.query.trimmingCharacters(in: .whitespaces)
        return SettingsCatalog.pages.filter { tr($0.label).localizedCaseInsensitiveContains(q) || $0.label.localizedCaseInsensitiveContains(q) }
    }

    private var rows: [SettingsCatalog.Hit] {
        var seen = Set<String>()
        return (index?.matches(center.query) ?? []).map { hits[$0] }.filter { seen.insert("\($0.page.id)\(tr($0.row.label))").inserted }.prefix(12).map { $0 }
    }

    @ViewBuilder private var results: some View {
        let pages = pages, rows = rows
        if pages.isEmpty && rows.isEmpty {
            Text(tr("No settings match that.")).font(.system(size: 13)).foregroundStyle(Theme.inkMuted)
        }
        if !pages.isEmpty {
            Section(tr("Pages")) { ForEach(pages) { row($0) } }
        }
        if !rows.isEmpty {
            Section(tr("Settings")) {
                ForEach(rows) { h in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(tr(h.row.label)).font(.system(size: 13)).lineLimit(2)
                        Text(h.page.tabs.count > 1 ? "\(tr(h.page.label)) › \(tr(h.tab.label))" : tr(h.page.label))
                            .font(.system(size: 11)).foregroundStyle(Theme.inkSubtle)
                    }
                    .padding(.vertical, 2)
                    .quietSelection()
                    .tag("hit:" + h.id)
                }
            }
        }
    }

    private func pick(_ id: String?) {
        guard let id else { return }
        if id == "more" { withAnimation(Motion.quick) { center.showMore.toggle() }; return }
        if id.hasPrefix("hit:") {
            if let h = hits.first(where: { "hit:" + $0.id == id }) { open(h) }
        } else if center.query.isEmpty ? id != center.page || !center.inner.isEmpty : true {
            center.show(page: id)
            center.query = ""
        }
    }

    private func open(_ h: SettingsCatalog.Hit) {
        center.show(page: h.page.id, tab: h.tab.id, row: h.row.id)
        center.query = ""
        searching = false
    }

    private func openFirst() {
        if let p = pages.first { pick(p.id) } else if let h = rows.first { open(h) }
        searching = false
    }
}
