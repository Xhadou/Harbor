import HarborKit
import SwiftUI

/// The settings this profile changed on this device, newest first. Never synced.
struct RecentChanges {
    private let store: Store
    private let key: String
    static let most = 5

    init(_ store: Store, profile: String) { self.store = store; key = "harbor.settings.changed.\(profile)" }

    var ids: [String] { (store.string(key)?.split(separator: "\n") ?? []).map(String.init) }

    func forget() { store.remove(key) }

    func record(_ rows: [String]) {
        guard !rows.isEmpty else { return }
        store.set((rows + ids.filter { !rows.contains($0) }).prefix(Self.most).joined(separator: "\n"), for: key)
    }
}

/// The words offered before a search of Settings is typed: only those that find something.
enum SettingsChips {
    static let words = [trKey("Subtitles"), trKey("Quality"), trKey("PIN"), trKey("Trakt"), trKey("Addons"), trKey("Language"), trKey("Downloads"), trKey("Trailers"), trKey("Notifications"), trKey("Kids")]

    static func offered(_ words: [String], finds: (String) -> Bool) -> [String] { words.filter(finds) }

    @MainActor static func offered(_ app: AppModel) -> [String] {
        let search = SettingsCatalog.search(SettingsCatalog.hits(app))
        return offered(words.map { tr($0) }) { !search.matches($0).isEmpty }
    }
}

extension SettingsCatalog {
    /// What a row stands at, where that is short enough to say.
    @MainActor static func stands(_ row: SettingsRow, _ app: AppModel) -> String? {
        let now = row.get.map { $0(app) } ?? app.setting(row.id)
        let section = pages.lazy.flatMap(\.tabs).flatMap(\.sections).first { $0.rows.contains { $0.id == row.id } }
        if case .choices(_, let all) = section?.view { return all.first { $0.value == now?.string }.map { tr($0.label) } }
        switch row.control {
        case .toggle: return tr(now?.looseBool == true ? "On" : "Off")
        case .segments(let all): return all.first { $0.value == now }.map { $0.plain ? $0.label : tr($0.label) }
        case .menu(let all): return all(app).first { $0.value == now }.map { $0.plain ? $0.label : tr($0.label) }
        case .pick(_, let all): return all(app).first { $0.value == now?.text }?.label
        default: return row.says?(app)
        }
    }
}

/// Before anything is typed into the search of Settings.
struct SettingsBeforeSearch: View {
    let pick: (String) -> Void
    let go: (SettingsCatalog.Hit) -> Void
    @Environment(AppModel.self) private var app
    @State private var words: [String] = []

    var body: some View {
        let changed = recent
        Section {
            Wrap {
                ForEach(words, id: \.self) { word in
                    Button { pick(word) } label: { ChipLabel(words: word) }.buttonStyle(.sinks)
                }
            }
            .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        } header: { if !words.isEmpty { Text(tr("Try")) } }
        .onAppear { words = SettingsChips.offered(app) }
        if !changed.isEmpty {
            Section {
                ForEach(changed) { h in
                    Button { go(h) } label: { Line(tr(h.row.label), TitleLine.joined([tr(h.page.label), SettingsCatalog.stands(h.row, app)])) }
                }
            } header: { Text(tr("Recently changed")) }
        }
    }

    private var recent: [SettingsCatalog.Hit] {
        guard let p = app.active else { return [] }
        let hits = SettingsCatalog.hits(app)
        return RecentChanges(app.store, profile: p.syncId).ids.compactMap { id in hits.first { $0.row.id == id } }
    }
}
