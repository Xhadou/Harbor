import HarborKit
import SwiftUI

/// The profile's own collections, then the film series TMDB knows.
struct CollectionsPage: View {
    @Environment(AppModel.self) private var app
    var body: some View {
        if let b = app.browse { Collections(session: b).id(ObjectIdentifier(b)) } else { WaitingPage() }
    }
}

private struct Collections: View {
    let session: BrowseSession
    @State private var text = ""
    @State private var category: String?
    @State private var list: SagaListModel?
    /// What it is a list of.
    @State private var listed: Asked?
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size

    private var columns: [GridItem] { Array(repeating: GridItem(.flexible(), spacing: Theme.gap), count: size.isAccessibilitySize ? 1 : 2) }
    private var query: String { text.trimmingCharacters(in: .whitespaces) }
    /// Film series are films: with Movies held there are none here.
    private var hasSeries: Bool { !app.heldPlaces.contains(.movies) }
    private struct Asked: Equatable { var text: String, category: String?, on: Bool }

    var body: some View {
        let own = session.mine.filter { query.isEmpty || $0.name.localizedStandardContains(query) }
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.rows) {
                if query.isEmpty || !own.isEmpty { mine(own) }
                if hasSeries { series } else if own.isEmpty, !query.isEmpty { Nothing(symbol: "magnifyingglass", title: tr("Nothing found for \"{q}\"", ["q": query])).frame(maxWidth: .infinity) }
            }
            .padding(.top, 8).padding(.bottom, 40)
        }
        .background(Theme.canvas).navigationTitle(tr("Collections")).navigationBarTitleDisplayMode(.large)
        .searchable(text: $text, prompt: tr("Search collections")).autocorrectionDisabled()
        .toolbar { if !session.isKid { ToolbarItem(placement: .topBarTrailing) { Button(tr("New collection"), systemImage: "plus") { app.make() } } } }
        .animation(Motion.open, value: own.map(\.id))
        .task(id: Asked(text: query, category: category, on: hasSeries)) {
            let asked = Asked(text: query, category: category, on: hasSeries)
            // Back from a series: the list as it was left, and on with it where it was left half way.
            if let list, listed == asked { return list.resume() }
            guard hasSeries else { list?.stop(); list = nil; listed = nil; return }
            guard session.hasKey else { return }
            let next = SagaListModel(session.browsing.sagas(query.count > 1 ? .search(query) : category.map(SagaView.category) ?? .all))
            next.more()
            // What stood there stays until the next is known.
            if list != nil { for _ in 0..<60 where next.loading { guard (try? await Task.sleep(for: .milliseconds(50))) != nil else { return next.stop() } } }
            list?.stop()
            listed = asked
            withAnimation(Motion.quick) { list = next }
        }
        .onDisappear { list?.stop() }
    }

    @ViewBuilder private func mine(_ own: [TitleCollection]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            ShelfHead(title: tr("Your collections"))
            if own.isEmpty {
                Nothing(symbol: "rectangle.stack", title: tr("Make your first collection"), text: tr("Films and shows that belong together, in your order."), action: tr("New collection")) { app.make() }.frame(maxWidth: .infinity)
            } else {
                LazyVGrid(columns: columns, spacing: Theme.gap) { ForEach(own) { OwnTile(collection: $0) } }.padding(.horizontal, Theme.inset)
            }
        }
    }

    @ViewBuilder private var series: some View {
        VStack(alignment: .leading, spacing: 12) {
            ShelfHead(title: tr("Film series"))
            if !session.hasKey {
                Nothing(symbol: "key", title: tr("Film series need a TMDB key"), text: tr("It is free. Add one in Settings."), action: app.canOpenSettings ? tr("Open Settings") : nil) { app.openSettings(page: "advanced", tab: "metadata") }.frame(maxWidth: .infinity)
            } else {
                if query.count < 2 { categories }
                if let list {
                    let items = list.picked + list.found
                    if items.isEmpty, let why = list.failure { Failed(why: why, retry: list.more).frame(maxWidth: .infinity) }
                    else if items.isEmpty, list.done { Nothing(symbol: "magnifyingglass", title: tr("Nothing found for \"{q}\"", ["q": query])).frame(maxWidth: .infinity) }
                    else {
                        LazyVGrid(columns: columns, spacing: Theme.gap) {
                            ForEach(items) { s in
                                SagaTile(item: s, sagas: session.sagas, width: nil, row: "sagas").onAppear { if s.id == items.last?.id { list.more() } }
                            }
                            if list.loading { waiting }
                        }
                        .padding(.horizontal, Theme.inset)
                        if list.failure != nil { Missing(words: tr("Couldn't load more."), retry: list.more) }
                    }
                } else { LazyVGrid(columns: columns, spacing: Theme.gap) { waiting }.padding(.horizontal, Theme.inset) }
            }
        }
    }

    private var waiting: some View { ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.card).fill(Theme.surface).aspectRatio(16 / 9, contentMode: .fit) }.accessibilityHidden(true) }

    private var categories: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                chip(tr("All"), on: category == nil) { category = nil }
                ForEach(collectionCategories, id: \.self) { c in chip(Words.current.text(c), on: category == c) { category = c } }
            }
        }
        .contentMargins(.horizontal, Theme.inset, for: .scrollContent).scrollIndicators(.hidden).scrollClipDisabled().sensoryFeedback(.selection, trigger: category)
    }

    private func chip(_ words: String, on: Bool, _ go: @escaping () -> Void) -> some View {
        Button { withAnimation(Motion.quick, go) } label: {
            Text(verbatim: words).font(.subheadline.weight(.medium)).foregroundStyle(on ? Color.black : Theme.ink).padding(.horizontal, 16).frame(minHeight: 36).background(on ? Color.white : Theme.surface, in: .capsule).frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.sinks).accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// One of the profile's own, as a picture with its name on it.
struct OwnTile: View {
    let collection: TitleCollection
    @Environment(AppModel.self) private var app

    var body: some View {
        // Like its page: what a PIN holds is neither counted nor pictured.
        let collection = collection.open(app.heldPlaces), from = "own|\(collection.id)", first = collection.titles.first
        Button { Way.shared.open(.collection(collection.id), from: from) } label: {
            NameTile(name: collection.name, note: Self.note(self.collection, app.heldPlaces), art: collection.coverImage ?? collection.bgImage ?? first.flatMap { Portraits.shared.wide($0, app.browse) }, or: collection.cover, source: from)
        }
        .buttonStyle(.sinks).seeksArt(of: collection.coverImage == nil && collection.bgImage == nil ? first : nil)
        .contentShape(.contextMenuPreview, .rect(cornerRadius: Theme.card))
        .contextMenu { CollectionMenu(collection: self.collection) }
    }

    /// How many of its titles are open, or that a PIN holds them all.
    static func note(_ whole: TitleCollection, _ locked: Set<Place>) -> String {
        let open = whole.open(locked)
        return open.items.isEmpty && !whole.items.isEmpty ? tr("Locked by this profile's PIN") : titleCount(open.titles.count)
    }
}

/// What can be done with a collection of one's own, on its card and on its page.
struct CollectionMenu: View {
    let collection: TitleCollection
    /// Its own page closes with it.
    var closes: () -> Void = {}
    @Environment(AppModel.self) private var app

    var body: some View {
        Button(tr("Edit"), systemImage: "pencil") { app.edit(collection) }
        Menu(tr("Show as a row on"), systemImage: "rectangle.grid.1x2") {
            let on = app.browse?.collectionRows.pages(with: collection.id) ?? []
            ForEach(CollectionPages.offered(Set(app.places)), id: \.self) { p in
                let full = !on.contains(p) && app.isFull(p, for: collection.id)
                Toggle(isOn: Binding { on.contains(p) } set: { app.show(collection, on: p, $0) }) {
                    Text(CollectionWords.page(p))
                    if full { Text(CollectionWords.why(.pageFull)) }
                }
                .disabled(full)
            }
        }
        Divider()
        Button(tr("Delete collection"), systemImage: "trash", role: .destructive) { closes(); app.takeAway(collection) }
    }
}

enum CollectionPages {
    /// Pages the profile has; Home is always there.
    static func offered(_ places: Set<Place>) -> [CollectionRows.Page] {
        CollectionRows.Page.allCases.filter { switch $0 { case .home: true; case .movies: places.contains(.movies); case .shows: places.contains(.shows); case .anime: places.contains(.anime) } }
    }
}
