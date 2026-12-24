import HarborKit
import SwiftUI

extension TitleCollection.Item {
    init(ref t: TitleRef) { self.init(id: t.id, type: t.type, name: t.name, poster: t.poster) }
}

extension TitleCollection {
    var titles: [TitleRef] { items.compactMap(\.meta).map(TitleRef.init) }
    /// The picture its owner chose, or the first title's.
    var cover: String? { coverImage ?? bgImage ?? titles.lazy.compactMap(\.backdrop).first }
}

/// Why a change to a collection didn't happen, in words.
enum CollectionWords {
    static func why(_ f: MyCollections.Failure) -> String {
        switch f {
        case .unreadable: tr("Your collections couldn't be read, so nothing was changed.")
        case .missing: tr("This collection is no longer here.")
        case .full: tr("It is full. Take something out first.")
        case .invalid: tr("Give it a name first.")
        }
    }

    static func kind(_ type: String) -> String { type == "movie" ? tr("Movie") : type == "manga" ? tr("Manga") : tr("Series") }

    static func kind(_ k: CollectionSearch.Kind) -> String {
        switch k { case .all: tr("All"); case .movies: tr("Movies"); case .series: tr("Series") }
    }

    static func page(_ p: CollectionRows.Page) -> String {
        switch p { case .home: tr("Home"); case .movies: tr("Movies"); case .shows: tr("Shows"); case .anime: tr("Anime") }
    }
}

/// One of the profile's collections: its cover, or the first of its posters side by side.
struct MineCard: View {
    let collection: TitleCollection
    let width: CGFloat
    let lit: Bool
    var edit: (() -> Void)?
    var delete: (() -> Void)?

    var body: some View {
        let height = (width * 9 / 16).rounded()
        let posters = collection.coverImage == nil ? Array(collection.titles.compactMap(\.poster).prefix(3)) : []
        VStack(alignment: .leading, spacing: 8) {
            ZStack {
                Theme.elevated
                if posters.count == 3 {
                    HStack(spacing: 2) {
                        ForEach(Array(posters.enumerated()), id: \.offset) { _, p in
                            CardPicture(p, width: width / 3, height: height).frame(width: (width - 4) / 3, height: height).clipped()
                        }
                    }
                } else if let art = collection.cover {
                    CardPicture(art, width: width, height: height).frame(width: width, height: height)
                } else {
                    Image(systemName: "rectangle.stack").font(.system(size: 28, weight: .light)).foregroundStyle(Theme.inkSubtle)
                }
            }
            .frame(width: width, height: height)
            .clipShape(.rect(cornerRadius: Theme.cardRadius))
            .overlay(alignment: .topTrailing) {
                if lit, let edit, let delete {
                    HStack(spacing: 6) {
                        CollectionTool(symbol: "pencil", label: tr("Edit"), action: edit)
                        CollectionTool(symbol: "trash", label: tr("Delete"), danger: true, action: delete)
                    }
                    .padding(8).transition(.opacity)
                }
            }
            .animation(Motion.quick, value: lit)
            .lift(lit, width: width)
            VStack(alignment: .leading, spacing: 2) {
                Text(collection.name).font(Typeface.cardTitle).foregroundStyle(lit ? Theme.ink : Theme.ink.opacity(0.92))
                Text(titleCount(collection.items.count)).font(Typeface.cardCaption).foregroundStyle(Theme.inkSubtle)
            }
            .lineLimit(1)
            .frame(width: width, height: CardSizes.words, alignment: .topLeading)
            .belowLift(lit, width: width, height: height)
        }
    }
}

/// A round button on a lifted card's picture.
struct CollectionTool: View {
    let symbol: String
    let label: String
    var danger = false
    let action: () -> Void
    @State private var over = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).frame(width: 30, height: 30)
                .background(over && danger ? AnyShapeStyle(Theme.danger) : AnyShapeStyle(.black.opacity(over ? 0.85 : 0.6)), in: .circle).contentShape(Circle())
        }
        .buttonStyle(.plain).onHover { over = $0 }.animation(Motion.quick, value: over).help(label).accessibilityLabel(label)
    }
}

/// The pages a collection can stand on as a row, ticked where it does (add-to-page-menu.tsx).
struct RowOnMenu: View {
    let model: AppModel
    let collection: TitleCollection

    var body: some View {
        let on = model.browse?.collectionRows.pages(with: collection.id) ?? []
        PanelHeading { Text(tr("Show as a row on")) }
        ForEach(CollectionRows.Page.allCases, id: \.self) { p in PanelChoice(CollectionWords.page(p), on: on.contains(p)) { model.show(collection, on: p, !on.contains(p)) } }
        PanelRule()
        PanelWords(tr("The collection shows up as its own row you can reorder or hide from that page."))
    }
}

struct MineMenu: View {
    let model: AppModel
    let collection: TitleCollection

    var body: some View {
        Button(tr("Open"), systemImage: "rectangle.stack") { model.open(.collection(collection.id), from: nil) }
        Button(tr("Edit"), systemImage: "pencil") { model.edit(collection) }
        PanelMenu(tr("Add to page"), systemImage: "square.grid.2x2") { RowOnMenu(model: model, collection: collection) }
        if model.extras.social.on { Button(tr("Send to a friend"), systemImage: "paperplane") { model.send(collection) } }
        PanelRule()
        Button(tr("Delete collection"), systemImage: "trash", role: .destructive) { model.deleting = collection }
    }
}

/// One of the profile's collections in full: its titles, in its order, which dragging changes.
struct MyCollectionScreen: View {
    let model: AppModel
    let session: BrowseSession
    let id: String
    let active: Bool
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @State private var over: String?
    @State private var kind = CollectionSearch.Kind.all
    @FocusState private var focused: Bool

    private var collection: TitleCollection? { session.mine.first { $0.id == id } }

    @Environment(\.cardLook) private var look

    var body: some View {
        let all = collection?.titles ?? [], titles = CollectionSearch.of(kind, all) { $0.isMovie }, target = over, films = all.count { $0.isMovie }
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: { [.init(row: "items", items: titles.map(\.id), columns: shape.columns)] }) { sizes in
            let _ = (shape.columns = sizes.columns)
            if let c = collection {
                ArtHead(art: c.bgImage ?? c.cover, title: c.name, note: ([titleCount(c.items.count)] + c.tags).joined(separator: " · "), text: c.description) {
                    if let first = all.first(where: { !session.isWatched($0) }) ?? all.first {
                        Button { model.playTitle(first) } label: { Label(tr("Play {name}", ["name": first.name]), systemImage: "play.fill") }.buttonStyle(OnArtButton(primary: true))
                    }
                    Button { model.edit(c) } label: { Label(tr("Edit"), systemImage: "pencil") }.buttonStyle(OnArtButton())
                    if model.extras.social.on { Button { model.send(c) } label: { Label(tr("Send to a friend"), systemImage: "paperplane") }.buttonStyle(OnArtButton()) }
                    PanelMenu { RowOnMenu(model: model, collection: c) } label: { Label(tr("Add to page"), systemImage: "square.grid.2x2") }.buttonStyle(OnArtButton())
                    Button { model.edit(c) } label: { Label(tr("Add titles"), systemImage: "plus") }.buttonStyle(OnArtButton())
                }
                if all.isEmpty {
                    PageNote(symbol: "plus.rectangle.on.rectangle", title: tr("Nothing here yet."), text: tr("This collection is empty."), action: (tr("Add titles"), { model.edit(c) }))
                } else {
                    if films > 0, films < all.count {
                        PillPicker(counted: CollectionSearch.Kind.allCases.map { k in (k, CollectionWords.kind(k), CollectionSearch.of(k, all) { $0.isMovie }.count) }, value: $kind)
                            .padding(.horizontal, Theme.pageInset).padding(.top, 8).padding(.bottom, 22)
                    }
                    grid(c, titles, target, sizes).padding(.top, 8)
                }
            }
        }
        .onAppear { nav.onDwell = { i in if let t = collection?.titles.first(where: { $0.id == i.item }) { session.rested(on: t) } } }
    }

    private func grid(_ c: TitleCollection, _ titles: [TitleRef], _ target: String?, _ sizes: CardSizes) -> some View {
        let w = sizes.gridPoster, places = Dictionary(uniqueKeysWithValues: c.titles.enumerated().map { ($1.id, $0) })
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: CardSizes.gridGap, alignment: .top), count: sizes.columns), alignment: .leading, spacing: 24) {
            ForEach(titles) { t in
                let i = places[t.id] ?? 0, kind = CollectionWords.kind(t.type)
                CardButton(id: CardID(row: "items", item: t.id), nav: nav, press: { rect in model.open(t, from: rect.map { PageOrigin(rect: $0, art: t.poster) }) }) { lit in
                    PosterCard(title: t, width: w, lit: lit, watched: session.isWatched(t), badge: c.numbered ? [String(i + 1), kind].compactMap { $0 }.joined(separator: " · ") : kind)
                        .frame(height: look.height(poster: w * 1.5), alignment: .top)
                        .panelMenu {
                            TitleMenu(model: model, session: session, title: t)
                            PanelRule()
                            Button(tr("Move earlier"), systemImage: "arrow.backward") { move(c, t.id, to: i - 1) }.disabled(i == 0)
                            Button(tr("Move later"), systemImage: "arrow.forward") { move(c, t.id, to: i + 1) }.disabled(i == places.count - 1)
                            Button(tr("Take out of this collection"), systemImage: "minus.circle") { model.put(t, in: c, false) }
                        }
                }
                .opacity(target == t.id ? 0.55 : 1)
                .draggable(t.id) { RemoteImage(t.poster, width: 90, height: 135).frame(width: 90, height: 135).clipShape(.rect(cornerRadius: 8)) }
                .dropDestination(for: String.self) { dropped, _ in
                    guard let from = dropped.first, places[from] != nil else { return false }
                    move(c, from, to: i)
                    return true
                } isTargeted: { on in withAnimation(Motion.quick) { over = on ? t.id : over == t.id ? nil : over } }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .id("items")
    }

    private func move(_ c: TitleCollection, _ item: String, to: Int) {
        var order = c.items.map(\.id)
        guard let from = order.firstIndex(of: item), from != to, order.indices.contains(to) else { return }
        order.insert(order.remove(at: from), at: to)
        do throws(MyCollections.Failure) {
            _ = try session.collections.reorder(c.id, order)
            withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { session.reloadCollections() }
            model.collectionsOnHome()
        } catch { model.say(CollectionWords.why(error), "exclamationmark.triangle") }
    }
}
