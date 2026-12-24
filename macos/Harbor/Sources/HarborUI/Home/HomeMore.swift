import HarborKit
import Observation
import SwiftUI

/// The rest of Home's rows: a row goes on as its end comes near, and "View all" opens it as a page
/// (customizable-rows.tsx, home.tsx `loadMore`). What came so is not part of Home's arrangement, nor
/// kept for the next launch.
@MainActor
@Observable
final class HomeMore {
    @ObservationIgnored private unowned let app: AppModel
    private struct Rest { var after: [String]; var items: [TitleRef] }
    private var rests: [String: Rest] = [:]
    @ObservationIgnored private var grids: [String: GridModel] = [:]
    @ObservationIgnored private var asking: Set<String> = []
    @ObservationIgnored private var specs: [String: RowSpec] = [:]
    @ObservationIgnored private var catalogues: [String: AddonCatalogue] = [:]
    @ObservationIgnored private weak var from: BrowseSession?

    /// A row is for looking along; what lies further is for its page.
    static let most = 100

    init(app: AppModel) { self.app = app }

    /// Whose the lists are changed: everything anew.
    private func current() -> BrowseSession? {
        guard let b = app.browse, !b.isKid else { return nil }
        if from !== b {
            from = b
            grids = [:]
            specs = Dictionary(b.browsing.homeRows().map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
            catalogues = Dictionary(AddonCatalogue.of(b.descriptors).map { ("\($0.base)|\($0.type)|\($0.catalogId)", $0) }, uniquingKeysWith: { a, _ in a })
        }
        return b
    }

    func grid(_ id: String) -> GridModel? {
        guard let b = current() else { return nil }
        if let c = catalogues[id] { return app.extras.catalogues.grid(c) }
        if let g = grids[id] { return g }
        guard let s = specs[id] else { return nil }
        let g = GridModel(b.browsing.grid(of: s))
        grids[id] = g
        return g
    }

    /// The row's titles as far as they were asked for.
    func items(_ row: ShelfRow) -> [TitleRef] {
        guard row.ranked != true, let r = rests[row.id], r.after == raw(row).map(\.id) else { return row.items }
        let here = Set(row.items.map(\.id))
        return row.items + r.items.filter { !here.contains($0.id) }
    }

    /// The row as it was loaded, before what is seen or shown elsewhere was left out.
    private func raw(_ row: ShelfRow) -> [TitleRef] { app.allRows.first { $0.id == row.id }?.items ?? row.items }

    func page(_ row: ShelfRow) -> Page? {
        guard current() != nil else { return nil }
        if let c = catalogues[row.id] { return .list(.catalogue(c, genre: nil)) }
        return specs[row.id].map { .list(.home($0.key, title: row.ranked == true ? tr($0.title) : row.title)) }
    }

    func more(_ row: ShelfRow) {
        guard row.ranked != true, items(row).count < Self.most, let grid = grid(row.id), asking.insert(row.id).inserted else { return }
        Task {
            await fill(row, grid)
            asking.remove(row.id)
        }
    }

    private func fill(_ row: ShelfRow, _ grid: GridModel) async {
        let first = raw(row).map(\.id), known = Set(first), fits = app.rowFilter(), room = max(0, Self.most - row.items.count)
        let had = rests[row.id].map { $0.after == first ? $0.items.count : 0 } ?? 0
        var rest = Self.rest(grid, known, fits, room)
        // A page can hold nothing the row hasn't.
        while rest.count <= had, !grid.done {
            await grid.next()
            rest = Self.rest(grid, known, fits, room)
            if grid.failure != nil { break }
        }
        guard rest.count > had, from === app.browse else { return }
        withAnimation(Motion.pick(Motion.quick, reduce: app.reduceMotion)) { rests[row.id] = Rest(after: first, items: rest) }
    }

    private static func rest(_ grid: GridModel, _ known: Set<String>, _ fits: (TitleRef) -> Bool, _ room: Int) -> [TitleRef] {
        Array(grid.items.filter { !known.contains($0.id) && fits($0) }.prefix(room))
    }
}

/// One of Home's rows in full.
struct HomeRowScreen: View {
    let model: AppModel
    let session: BrowseSession
    let key: String
    let title: String
    let active: Bool
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @FocusState private var focused: Bool

    /// What the row has is there at once.
    private var items: [TitleRef] {
        let g = model.extras.homeMore.grid(key)?.items ?? []
        return g.isEmpty ? model.allRows.first { $0.id == key }?.items ?? [] : g
    }

    var body: some View {
        let grid = model.extras.homeMore.grid(key), items = items
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: { [.init(row: "grid", items: items.map(\.id), columns: shape.columns)] }) { sizes in
            let _ = (shape.columns = sizes.columns)
            PageHeading(title: title, under: true).padding(.bottom, 28)
            if let why = grid?.failure, items.isEmpty { FailureNote(why: why, model: model, retry: { grid?.more() }) } else {
                TitleGridView(model: model, session: session, nav: nav, row: "grid", items: items, sizes: sizes, loading: grid?.done == false, more: { grid?.more() })
            }
        }
        .onAppear {
            if grid?.items.isEmpty == true { grid?.more() }
            nav.onDwell = { id in if let t = self.items.first(where: { $0.id == id.item }) { session.rested(on: t) } }
        }
    }
}
