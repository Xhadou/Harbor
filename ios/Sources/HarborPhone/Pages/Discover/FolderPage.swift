import HarborKit
import SwiftUI

/// A folder of lists the profile brought to Home: each list a row, or one at a time as a grid; with `list`, that one in full.
struct FolderPage: View {
    let row: String
    let folder: String
    let list: String?
    @Environment(AppModel.self) private var app
    @State private var grids: [String: GridModel] = [:]
    @State private var asked = false
    @State private var picked: String?

    private var shown: SourceFolder? { app.folder(row, folder) }
    private var lists: [SourceFolder.Source] { shown?.sources.filter { $0.list != .unknown && (list == nil || $0.id == list) } ?? [] }

    var body: some View {
        let f = shown, now = picked ?? lists.first?.id
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.rows) {
                if let f, !lists.isEmpty {
                    if list != nil { GridView(id: "grid", grid: grids[lists[0].id]) } else if f.isGrid {
                        if lists.count > 1 {
                            Picker(f.title, selection: Binding { now ?? "" } set: { picked = $0 }) { ForEach(lists) { Text(app.name($0, in: f)).tag($0.id) } }
                                .pickerStyle(.menu).tint(Theme.ink).padding(.horizontal, Theme.inset - 12).padding(.bottom, -16)
                        }
                        GridView(id: "grid", grid: now.flatMap { grids[$0] }).id(now)
                    } else { rows(f) }
                } else { Nothing(symbol: "folder", title: tr("Nothing here yet!")).frame(minHeight: 480) }
            }
            .padding(.top, 8).padding(.bottom, 40)
        }
        .background(Theme.canvas).navigationTitle(title).navigationBarTitleDisplayMode(.large)
        .toolbar {
            if let f, list == nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(f.isGrid ? tr("Classic layout") : tr("Grid layout"), systemImage: f.isGrid ? "list.bullet" : "square.grid.3x3") { let row = row, id = folder, grid = !f.isGrid; app.arrangeHome { $0 = HomeArrangement.lay($0, source: row, folder: id, grid: grid) } }
                }
            }
        }
        .animation(Motion.quick, value: f?.isGrid)
        .task {
            guard !asked else { return }
            asked = true
            for s in lists { grids[s.id] = app.grid(s) }
            for g in grids.values { g.more() }
        }
    }

    private var title: String {
        guard let f = shown else { return "" }
        return list == nil || f.sources.count == 1 ? f.title : lists.first.map { app.name($0, in: f) } ?? f.title
    }

    @ViewBuilder private func rows(_ f: SourceFolder) -> some View {
        let here = lists.compactMap { s in grids[s.id].map { (s, $0) } }
        if asked, here.allSatisfy({ $0.1.items.isEmpty && ($0.1.done || $0.1.failure != nil) }) {
            if let why = here.compactMap(\.1.failure).first { Failed(why: why) { here.forEach { $0.1.more() } }.frame(minHeight: 480) } else { Nothing(symbol: "folder", title: tr("Nothing here yet!")).frame(minHeight: 480) }
        }
        ForEach(here, id: \.0.id) { s, g in
            if !g.items.isEmpty { TitleShelf(id: s.id, title: app.name(s, in: f), items: g.items, more: { app.open(.folderList(row, folder, s.id)) }, goesOn: g.more) }
            else if !g.done, g.failure == nil { ShelfWaiting(title: app.name(s, in: f)) }
        }
    }
}
