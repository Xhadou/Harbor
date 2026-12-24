import HarborKit
import SwiftUI

/// One of an addon's own collections as a page of the titles in it (addon-collection.tsx). Where
/// its addon knows of none, it is an ordinary title after all and opens as one.
struct AddonCollectionScreen: View {
    let model: AppModel
    let session: BrowseSession
    let title: TitleRef
    let active: Bool
    @State private var members: [TitleRef]?
    @State private var art: String?
    @State private var story: String?
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @FocusState private var focused: Bool

    var body: some View {
        // Read here: they are set after the page appears, and its inside alone reading them isn't enough.
        let members = members, wide = art ?? title.background, story = story ?? title.description
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: { [.init(row: "titles", items: members?.map(\.id) ?? [], columns: shape.columns)] }) { sizes in
            let _ = (shape.columns = sizes.columns)
            ArtHead(art: wide ?? title.poster, soft: wide == nil, poster: title.poster, kicker: tr("Collection"), title: title.name, note: members.flatMap { $0.isEmpty ? nil : titleCount($0.count) }, text: story) {}
            if members?.isEmpty == true {
                PageNote(symbol: "rectangle.stack", title: tr("No titles found in this collection."), text: "")
            } else {
                TitleGridView(model: model, session: session, nav: nav, row: "titles", items: members ?? [], sizes: sizes, loading: members == nil).padding(.top, 8)
            }
        }
        .task { await load() }
        .onAppear { nav.onDwell = { id in if let t = self.members?.first(where: { $0.id == id.item }) { session.rested(on: t) } } }
    }

    private func load() async {
        guard members == nil else { return }
        if let known = title.members, !known.isEmpty { return withAnimation(Motion.quick) { members = known } }
        guard let base = model.addons.first(where: { $0.origin == title.origin })?.base, title.origin != nil else { return plain() }
        do {
            let c = try await session.browsing.collection(at: base, type: title.type, id: title.id)
            if c.members.isEmpty { return plain() }
            withAnimation(Motion.quick) { art = c.background; story = c.story; members = c.members.map(TitleRef.init) }
        } catch {}
    }

    private func plain() {
        guard model.pages.last?.page == .addonCollection(title) else { return withAnimation(Motion.quick) { members = [] } }
        var t = title
        t.members = nil
        model.turn(to: .title(t))
    }
}
