import HarborKit
import Observation
import SwiftUI

struct SagaItem: Identifiable, Equatable {
    var saga: Saga
    var backdrop: String?
    var id: String { "c\(saga.id)" }
}

/// TMDB's film collections: Discover's row and the Collections page. The picked ones come without
/// a picture or a count, so each card asks for its own when it is shown.
@MainActor
@Observable
final class SagasModel {
    struct Facts: Equatable { var backdrop: String?; var count: Int; var poster: String? }
    /// What one of them plays, and the years it spans, once its card is rested on.
    struct Next: Equatable { var film: TitleRef?; var years: String? }

    let front: [SagaItem]
    /// Each card holds its own answer: several arriving in one turn, all drawn from here, left some cards as they were.
    @ObservationIgnored private var facts: [Int: Facts] = [:]
    @ObservationIgnored private var next: [Int: Next] = [:]
    @ObservationIgnored private var asked: [Int: Task<Facts?, Never>] = [:]
    @ObservationIgnored private let browsing: Browsing

    init(_ session: BrowseSession) {
        browsing = session.browsing
        front = Self.items(session.browsing.viewer.isKid ? [] : Array(collectionsCatalog.prefix(30).map { Saga(id: $0.id, name: $0.name) }))
    }

    static func items(_ s: [Saga]) -> [SagaItem] { s.map { SagaItem(saga: $0, backdrop: $0.backdrop) } }

    func art(_ s: Saga) -> String? { facts[s.id]?.backdrop ?? s.backdrop }
    func count(_ s: Saga) -> Int? { facts[s.id]?.count ?? s.count }

    func poster(_ s: Saga) -> String? { facts[s.id]?.poster }
    func next(_ s: Saga) -> Next? { next[s.id] }

    /// The next of its films to watch (collection-film.ts).
    func film(_ s: Saga, watched: (TitleRef) -> Bool) async -> Next? {
        guard let c = try? await browsing.saga(s.id, name: s.name) else { return nil }
        let found = Next(film: CollectionPick.film(c.parts, today: browsing.clock.today) { watched(TitleRef($0)) }.map { TitleRef($0) }, years: CollectionPick.years(c.parts))
        next[s.id] = found
        return found
    }

    /// What isn't known of it yet; nil where all of it is.
    func ask(_ s: Saga, poster: Bool = false) async -> Facts? {
        guard facts[s.id] == nil, s.backdrop == nil || s.count == nil || poster else { return facts[s.id] }
        let task = asked[s.id] ?? Task { [browsing] in
            guard let c = try? await browsing.saga(s.id, name: s.name) else { return nil }
            return Facts(backdrop: c.backdrop ?? c.parts.lazy.compactMap(\.background).first, count: c.parts.count, poster: c.poster)
        }
        asked[s.id] = task
        let found = await task.value
        asked[s.id] = nil
        if let found { facts[s.id] = found }
        return found
    }
}

struct SagaCard: View {
    let saga: SagaItem
    let sagas: SagasModel
    let width: CGFloat
    let lit: Bool
    @State private var found: SagasModel.Facts?

    var body: some View {
        WideCard(name: saga.saga.name, caption: (found?.count ?? sagas.count(saga.saga)).map { tr("{count} films", ["count": $0]) } ?? " ", art: found?.backdrop ?? sagas.art(saga.saga), width: width, lit: lit)
            .task { let f = await sagas.ask(saga.saga); withAnimation(Motion.quick) { found = f } }
    }
}

/// One view of the list of collections: all, a category, or a search.
@MainActor
@Observable
final class SagaListModel {
    private(set) var picked: [SagaItem] = []
    private(set) var found: [SagaItem] = []
    private(set) var loading = true
    private(set) var done = false
    private(set) var failure: BrowseFailure?
    @ObservationIgnored private let feed: SagaFeed
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ feed: SagaFeed) {
        self.feed = feed
        Task { take(await feed.shown) }
    }

    func more() {
        guard task == nil, !done else { return }
        loading = true
        task = Task { [weak self, feed] in
            let s = await feed.more()
            guard let self, !Task.isCancelled else { return }
            take(s)
            loading = false
            task = nil
        }
    }

    func stop() { task?.cancel(); task = nil }

    private func take(_ s: SagaFeed.Shown) {
        if picked.count != s.picked.count { picked = SagasModel.items(s.picked) }
        if found.count != s.found.count { found = SagasModel.items(s.found) }
        done = s.done
        failure = s.failure
    }
}

/// Collections: the profile's own, then every saga there is (collections.tsx).
struct CollectionsPage: View {
    let model: AppModel
    let session: BrowseSession
    @State private var category: String?
    @State private var text = ""
    @State private var list: SagaListModel?
    @State private var nav = CardNav()
    @State private var viewport: CGSize = .zero
    @State private var shape = GridShape()
    @FocusState private var focused: Bool
    @FocusState private var searching: Bool
    @Environment(\.windowWidth) private var windowWidth

    private var view: SagaView {
        let q = text.trimmingCharacters(in: .whitespaces)
        if q.count >= 2 { return .search(q) }
        return category.map(SagaView.category) ?? .all
    }

    private var searches: Bool { if case .search = view { true } else { false } }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    if viewport.width > 0 {
                        let sizes = CardSizes(width: viewport.width, windowWidth: windowWidth)
                        let _ = (shape.columns = sizes.wideColumns)
                        PageHeading(title: Place.collections.title, note: tr("Your own, and every film series there is.")) {
                            Button { model.make() } label: { Label(tr("New collection"), systemImage: "plus") }.buttonStyle(PillButton(large: true))
                        }
                        mine(sizes).padding(.top, 34)
                        if session.hasKey { sagas(sizes) } else {
                            PageNote(symbol: "key", title: tr("Film series need a TMDB key"), text: tr("It is free. Add one in Settings."))
                        }
                    }
                }
                .padding(.bottom, 72)
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
            }
            .quiets(nav)
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .cardKeys(nav, focused: $focused, when: model.pages.isEmpty && !searching, model: model)
        .onAppear { nav.lines = lines }
        .onChange(of: view, initial: true) {
            guard session.hasKey else { return }
            list?.stop()
            let next = SagaListModel(session.browsing.sagas(view))
            next.more()
            withAnimation(Motion.quick) { list = next }
        }
    }

    private func lines() -> [CardNav.Line] {
        [.init(row: "mine", items: session.mine.map(\.id)), .init(row: "picked", items: list?.picked.map(\.id) ?? [], columns: shape.columns),
         .init(row: "found", items: list?.found.map(\.id) ?? [], columns: shape.columns)]
    }

    // MARK: The profile's own

    @ViewBuilder private func mine(_ sizes: CardSizes) -> some View {
        let picture = (sizes.wide * 9 / 16).rounded()
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: tr("Your collections"), kicker: session.mine.isEmpty ? nil : tr("{n} / {max}", ["n": session.mine.count, "max": MyCollections.most]))
            if session.mine.isEmpty {
                Button { model.make() } label: {
                    HStack(spacing: 16) {
                        Image(systemName: "rectangle.stack.badge.plus").font(.system(size: 22, weight: .light)).foregroundStyle(Theme.inkMuted)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(tr("Make your first collection")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                            Text(tr("Give it a name, then add titles from any card's menu or from here.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(18)
                    .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, Theme.pageInset)
                .transition(.opacity)
            } else {
                Strip(row: "mine", items: session.mine, nav: nav, cell: sizes.wide, height: picture + 8 + CardSizes.words) { c, rect in
                    model.open(.collection(c.id), from: rect.map { PageOrigin(rect: $0, art: c.cover, aspect: 9 / 16) })
                } card: { c, _, lit in
                    MineCard(collection: c, width: sizes.wide, lit: lit, edit: { model.edit(c) }, delete: { model.deleting = c }).panelMenu { MineMenu(model: model, collection: c) }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: session.mine)
        .id("mine")
    }

    // MARK: Everyone's

    @ViewBuilder private func sagas(_ sizes: CardSizes) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center) {
                Text(tr("Film series")).font(Typeface.title).foregroundStyle(Theme.ink)
                Spacer()
                PageSearchField(prompt: tr("Search every collection on TMDB..."), text: $text, focus: $searching).frame(width: 300)
            }
            .padding(.horizontal, Theme.pageInset)
            ScrollView(.horizontal) {
                PillPicker([(nil, tr("All"))] + collectionCategories.map { (Optional($0), GenreNames.shown($0)) }, value: $category).padding(.horizontal, Theme.pageInset)
            }
            .scrollIndicators(.never).followsPick()
            .opacity(searches ? 0.4 : 1)
            .disabled(searches)
            .animation(Motion.quick, value: searches)
        }
        .padding(.top, 48)
        .padding(.bottom, 28)
        if let list {
            VStack(alignment: .leading, spacing: 30) {
                if !list.picked.isEmpty {
                    let words = ["label": category.map { GenreNames.shown($0) } ?? tr("Featured"), "n": list.picked.count] as Words.Vars
                    Text(list.picked.count == 1 ? tr("{label} · {n} collection", words) : tr("{label} · {n} collections", words))
                        .font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.inkSubtle).padding(.leading, Theme.pageInset).padding(.bottom, -14)
                    grid("picked", list.picked, sizes)
                }
                if searches, list.done, list.found.isEmpty, list.failure == nil {
                    PageNote(symbol: "rectangle.stack", title: tr("Nothing matched. Try the franchise's first film name."), text: text)
                } else {
                    if !list.picked.isEmpty, !list.found.isEmpty { Text(tr("Every collection")).font(Typeface.heading).foregroundStyle(Theme.ink).padding(.leading, Theme.pageInset).padding(.bottom, -14) }
                    grid("found", list.found, sizes, loading: !list.done && list.failure == nil)
                }
                if let why = list.failure { FailureNote(why: why, model: model, retry: list.more) }
            }
            .id(view)
            .transition(.opacity)
        }
    }

    private func grid(_ row: String, _ items: [SagaItem], _ sizes: CardSizes, loading: Bool = false) -> some View {
        let w = sizes.gridWide, n = sizes.wideColumns, picture = (w * 9 / 16).rounded()
        return LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: CardSizes.gridGap, alignment: .top), count: n), alignment: .leading, spacing: 22) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, s in
                CardButton(id: CardID(row: row, item: s.id), nav: nav, press: { rect in
                    model.open(.saga(s.saga), from: rect.map { PageOrigin(rect: $0, art: session.sagas.art(s.saga), aspect: 9 / 16) })
                }) { lit in SagaCard(saga: s, sagas: session.sagas, width: w, lit: lit) }
                    .onAppear { if row == "found", i >= items.count - n * 2 { list?.more() } }
            }
            if loading { ForEach(0..<(n * 2 - items.count % n), id: \.self) { _ in CardPlaceholder(width: w, picture: picture) } }
        }
        .padding(.horizontal, Theme.pageInset)
        .id(row)
    }

    static let categoryKeys = [trKey("Sagas"), trKey("Superheroes")]
}

/// A saga's films, oldest first, over its own picture.
struct SagaScreen: View {
    let model: AppModel
    let session: BrowseSession
    let saga: Saga
    let active: Bool
    @State private var found: TmdbCollection?
    @State private var failure: BrowseFailure?
    @State private var nothing = false
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @FocusState private var focused: Bool

    private var films: [TitleRef] { found?.parts.map(TitleRef.init) ?? [] }

    var body: some View {
        // Read here: they are set after the page appears, and its inside alone reading them isn't enough.
        let found = found, failure = failure, nothing = nothing
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: { [.init(row: "films", items: films.map(\.id), columns: shape.columns)] }) { sizes in
            let _ = (shape.columns = sizes.columns)
            ArtHead(art: found?.backdrop ?? session.sagas.art(saga), title: saga.name,
                    note: (found?.parts.count ?? session.sagas.count(saga)).map { tr("{count} films", ["count": $0]) }, text: found?.overview) {
                if let first = films.first(where: { !session.isWatched($0) }) ?? films.first, !session.isKid || !films.isEmpty {
                    Button { model.playTitle(first) } label: { Label(tr("Play {name}", ["name": first.name]), systemImage: "play.fill") }.buttonStyle(OnArtButton(primary: true))
                    if !session.isKid { SaveAllButton(model: model, session: session, name: saga.name, films: films) }
                }
            }
            if let failure { FailureNote(why: failure, model: model) { Task { await load() } } } else if nothing {
                PageNote(symbol: "rectangle.stack", title: tr("Nothing here yet."), text: saga.name)
            } else {
                TitleGridView(model: model, session: session, nav: nav, row: "films", items: films, sizes: sizes, loading: found == nil).padding(.top, 8)
            }
        }
        .task { await load() }
        .onAppear { nav.onDwell = { id in if let t = films.first(where: { $0.id == id.item }) { session.rested(on: t) } } }
    }

    private func load() async {
        guard found == nil else { return }
        failure = nil
        do {
            let c = try await session.browsing.saga(saga.id, name: saga.name)
            withAnimation(Motion.quick) { found = c; nothing = c == nil }
        } catch is CancellationError {} catch { withAnimation(Motion.quick) { failure = (error as? BrowseFailure) ?? .unreachable } }
    }
}

/// Makes a collection of the profile's own out of a saga's films.
private struct SaveAllButton: View {
    let model: AppModel
    let session: BrowseSession
    let name: String
    let films: [TitleRef]

    var body: some View {
        if !films.isEmpty, !session.mine.contains(where: { $0.name == name }) {
            Button {
                do throws(MyCollections.Failure) {
                    _ = try session.collections.create(name, items: films.map(TitleCollection.Item.init(ref:)))
                    withAnimation(Motion.quick) { session.reloadCollections() }
                    model.collectionsOnHome()
                    model.say(tr("Saved to your collections."), "rectangle.stack")
                } catch { model.say(CollectionWords.why(error), "exclamationmark.triangle") }
            } label: { Label(tr("Add to my collections"), systemImage: "plus") }
                .buttonStyle(OnArtButton())
                .transition(.opacity)
        }
    }
}

/// The top of a page about a group of titles: its picture, name, and what can be done with it.
struct ArtHead<Actions: View>: View {
    let art: String?
    /// The picture is a poster: only its colours are used.
    var soft = false
    var poster: String?
    var kicker: String?
    /// In place of the name, where it can be had.
    var logo: String?
    let title: String
    var note: String?
    var text: String?
    @ViewBuilder let actions: () -> Actions
    @Environment(\.windowWidth) private var windowWidth
    @State private var noLogo = false

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            ZStack {
                RemoteImage(art, width: 1280, height: 480).frame(minWidth: 0, maxWidth: .infinity).frame(height: 460).scaleEffect(soft ? 1.25 : 1).blur(radius: soft ? 60 : 0).clipped()
                HeroShade()
            }
            .frame(height: 460)
            .clipped()
            .underSidebar()
            LinearGradient(colors: [Theme.canvas.opacity(0.75), .clear], startPoint: .leading, endPoint: .trailing).underSidebar()
            HStack(alignment: .bottom, spacing: 28) {
            if let poster, windowWidth >= 860 {
                RemoteImage(poster, width: 160, height: 240).frame(width: 160, height: 240).clipShape(.rect(cornerRadius: Theme.cardRadius)).shadow(color: .black.opacity(0.5), radius: 24, y: 14)
            }
            VStack(alignment: .leading, spacing: 10) {
                if let kicker { Text(kicker).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.inkMuted).padding(.bottom, -4) }
                if let logo, !noLogo {
                    LogoImage(url: logo, maxWidth: min(340, windowWidth * 0.45), maxHeight: 84, failed: $noLogo)
                        .accessibilityElement().accessibilityLabel(title).accessibilityAddTraits(.isHeader).padding(.vertical, 8).transition(.opacity)
                } else { Text(title).font(.system(size: 48, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.6).transition(.opacity) }
                if let note { Text(note).font(.system(size: 13, weight: .medium)).monospacedDigit().foregroundStyle(Theme.inkMuted) }
                if let text, !text.isEmpty { Text(text).font(Typeface.lead).foregroundStyle(Theme.ink.opacity(0.84)).lineLimit(3).frame(maxWidth: 620, alignment: .leading) }
                HStack(spacing: 12) { actions() }.padding(.top, 10)
            }
            }
            .padding(.horizontal, Theme.pageInset)
            .padding(.bottom, 32)
        }
        .frame(height: 460)
        .overlay(alignment: .bottom) { Theme.canvas.frame(height: 3).offset(y: 1).allowsHitTesting(false) }
    }
}
