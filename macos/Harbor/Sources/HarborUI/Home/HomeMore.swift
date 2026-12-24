import HarborKit
import Observation
import SwiftUI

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
