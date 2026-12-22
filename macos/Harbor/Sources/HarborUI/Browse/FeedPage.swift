import HarborKit
import SwiftUI

/// Discover, Movies, Shows, Anime and Kids: the big picture, then rows.
struct FeedPage: View {
    let model: AppModel
    let place: Place

    var body: some View {
        if let session = model.browse {
            FeedRows(model: model, session: session, place: place, feed: session.feed(place))
        } else {
            FeedLoading(title: place.title)
        }
    }
}

/// The page before its session is there: the same bones as while its rows load.
private struct FeedLoading: View {
    let title: String
    @Environment(\.windowWidth) private var windowWidth

    var body: some View {
        GeometryReader { geo in
            let sizes = CardSizes(width: geo.size.width, windowWidth: windowWidth)
            FeedBones(sizes: sizes, height: heroHeight(geo.size.height))
        }
        .accessibilityLabel(title)
    }
}

private struct FeedBones: View {
    let sizes: CardSizes
    let height: CGFloat

    var body: some View {
        VStack(alignment: .leading, spacing: 44) {
            VStack(alignment: .leading, spacing: 18) {
                Spacer()
                Bar(width: 340, height: 40)
                Bar(width: 460, height: 12)
                Bar(width: 400, height: 12)
                HStack(spacing: 12) { Bar(width: 96, height: 38); Bar(width: 120, height: 38) }.padding(.top, 6)
            }
            .padding(.leading, Theme.pageInset)
            .padding(.bottom, 36)
            .frame(height: height)
            .padding(.bottom, -8)
            ForEach(0..<3, id: \.self) { _ in RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5) }
        }
        // Both ends given, or the overflowing rows would widen it and stand centred.
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity, alignment: .topLeading)
        .clipped()
    }
}

func heroHeight(_ viewport: CGFloat) -> CGFloat { max(560, viewport * 0.74).rounded() }

private struct FeedRows: View {
    let model: AppModel
    let session: BrowseSession
    let place: Place
    let feed: FeedModel
    @State private var nav = CardNav()
    @State private var viewport: CGSize = .zero
    @FocusState private var focused: Bool
    @Environment(\.windowWidth) private var windowWidth

    /// Discover's tiles, each after so many rows of titles (discover.tsx).
    private enum Extra: String, CaseIterable { case genres, languages, collections, studios, networks, countries, people }

    private enum Section: Identifiable {
        case row(FeedModel.Row)
        case extra(Extra)
        var id: String { switch self { case .row(let r): r.key; case .extra(let e): "extra-\(e.rawValue)" } }
    }

    private var sections: [Section] {
        var out = feed.rows.map(Section.row)
        guard place == .discover, !out.isEmpty else { return out }
        // From the last one up, so each place still counts rows of titles.
        let places: [(Int, Extra)] = session.hasKey
            ? [(1, .genres), (3, .languages), (4, .collections), (5, .studios), (6, .networks), (7, .countries), (9, .people)]
            : [(1, .genres)]
        for (at, e) in places.reversed() { out.insert(.extra(e), at: min(at, out.count)) }
        return out
    }

    var body: some View {
        let sizes = CardSizes(width: viewport.width, windowWidth: windowWidth)
        let height = heroHeight(viewport.height)
        let sections = sections
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 44) {
                    if viewport.width > 0 {
                        head(height)
                        if place == .kids { ContinueRow(model: model, nav: nav, sizes: sizes) }
                        if !session.hasKey, !session.isKid, place != .anime, feed.state == .ready { KeyNote() }
                        ForEach(Array(sections.enumerated()), id: \.element.id) { i, s in
                            switch s {
                            case .row(let row): titles(row, sizes, first: i < 2)
                            case .extra(let e): extra(e, sizes)
                            }
                        }
                        foot
                    }
                }
                .padding(.bottom, 56)
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
            }
            .scrollIndicators(.automatic)
            .quiets(nav)
        }
        .overlay {
            if feed.state == .loading {
                FeedBones(sizes: sizes, height: height).background(Theme.canvas).transition(.opacity).allowsHitTesting(false)
            }
        }
        .animation(Motion.quick, value: feed.state)
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .cardKeys(nav, focused: $focused, when: model.pages.isEmpty, model: model)
        .onAppear {
            feed.start()
            nav.lines = lines
            nav.onDwell = { id in if let t = title(id) { session.rested(on: t) } }
        }
        .onChange(of: feed.rows.count, initial: true) { nav.lines = lines }
    }

    private func title(_ id: CardID) -> TitleRef? { feed.rows.first { $0.key == id.row }?.items.first { $0.id == id.item } }

    private var lines: () -> [CardNav.Line] {
        { [self] in
            var out: [CardNav.Line] = []
            if !feed.hero.isEmpty { out.append(.init(row: HeroView.row, items: HeroView.buttons)) }
            if place == .kids { out.append(ContinueRow.line(model)) }
            for s in sections {
                switch s {
                case .row(let r): out.append(.init(row: r.key, items: r.items.map(\.id)))
                case .extra(let e): out.append(.init(row: s.id, items: extraIds(e)))
                }
            }
            return out
        }
    }

    // MARK: Parts

    @ViewBuilder private func head(_ height: CGFloat) -> some View {
        if feed.state == .loading {
            Color.clear.frame(height: height)
        } else if feed.hero.isEmpty {
            PageHeading(title: place.title).id("top")
        } else {
            HeroView(model: model, items: feed.hero, height: height, nav: nav)
                .overlay(alignment: .topTrailing) {
                    if place == .discover { SurpriseButton(model: model, feed: feed).padding(.top, 60).padding(.trailing, Theme.pageInset) }
                }
                .padding(.bottom, -8)
                .id(HeroView.row)
        }
    }

    @ViewBuilder private var foot: some View {
        switch feed.state {
        case .failed(let why): FailureNote(why: why, model: model, retry: feed.retry)
        case .empty: PageNote(symbol: "film.stack", title: tr("Nothing to show yet"), text: tr("Install an addon with catalogs, or add a TMDB key in Settings."))
        case .ready where feed.missing > 0:
            HStack(spacing: 12) {
                Text(tr("Some rows couldn't be loaded.")).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                Button(tr("Try again"), action: feed.retry).buttonStyle(PillButton())
            }
            .padding(.leading, Theme.pageInset)
        default: EmptyView()
        }
    }

    private func titles(_ row: FeedModel.Row, _ sizes: CardSizes, first: Bool) -> some View {
        TitleRow(model: model, session: session, nav: nav, row: row.key, title: row.title, kicker: row.kicker, addon: row.addon, items: row.items,
                 ranked: row.ranked && row.key == "top10", sizes: sizes, first: first,
                 all: row.hasMore || row.items.count > 12 ? { model.open(.list(.row(place, key: row.key, title: row.title))) } : nil,
                 more: { feed.more(row.key) })
            .equatable()
    }

    // MARK: Discover's tiles

    private func extraIds(_ e: Extra) -> [String] {
        switch e {
        case .genres: Genres.movie.map(\.name)
        case .languages: TileList.languages.map(\.id)
        case .countries: TileList.countries.map(\.id)
        case .studios: TileList.studios.map(\.id)
        case .networks: TileList.networks.map(\.id)
        case .collections: session.sagas.front.map(\.id)
        case .people: session.ranks.front.map(\.id)
        }
    }

    @ViewBuilder private func extra(_ e: Extra, _ sizes: CardSizes) -> some View {
        switch e {
        case .genres: tiles(e, tr("Browse by Genre"), TileList.genres, sizes)
        case .languages: tiles(e, tr("Browse by Language"), TileList.languages, sizes)
        case .countries: tiles(e, tr("Browse by Country"), TileList.countries, sizes)
        case .studios: tiles(e, tr("Top studios"), TileList.studios, sizes)
        case .networks: tiles(e, tr("Top networks"), TileList.networks, sizes)
        case .collections:
            let id = "extra-\(e.rawValue)", picture = (sizes.wide * 9 / 16).rounded(), sagas = session.sagas
            RowSlot(id: id, height: 22 + CardSizes.headGap + picture + 8 + CardSizes.words) {
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    RowHeading(title: tr("Collections"), all: { model.backToPlace(.collections) })
                    Strip(row: id, items: sagas.front, nav: nav, cell: sizes.wide, height: picture + 8 + CardSizes.words) { s, rect in
                        model.open(.saga(s.saga), from: rect.map { PageOrigin(rect: $0, art: sagas.art(s.saga), aspect: 9 / 16) })
                    } card: { s, _, lit in
                        SagaCard(saga: s, sagas: sagas, width: sizes.wide, lit: lit)
                    }
                }
            }
        case .people:
            let id = "extra-\(e.rawValue)", ranks = session.ranks
            RowSlot(id: id, height: 22 + CardSizes.headGap + sizes.person + 10 + CardSizes.words) {
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    RowHeading(title: tr("Top People"), all: { model.open(.people) })
                    Strip(row: id, items: ranks.front, nav: nav, cell: sizes.person, height: sizes.person + 10 + CardSizes.words, spacing: 20) { p, rect in
                        model.open(.person(p), from: rect.map { PageOrigin(rect: $0, art: p.photo, aspect: 1, round: true) })
                    } card: { p, _, lit in
                        PersonCard(name: p.name, caption: p.note, photo: p.photo, width: sizes.person, lit: lit)
                    }
                }
                .task { await ranks.loadFront() }
            }
        }
    }

    private func tiles(_ e: Extra, _ title: String, _ list: [TileList.Tile], _ sizes: CardSizes) -> some View {
        let id = "extra-\(e.rawValue)", height = TileCard.height(sizes.tile)
        return RowSlot(id: id, height: 22 + CardSizes.headGap + height) {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: title)
                Strip(row: id, items: list, nav: nav, cell: sizes.tile, height: height) { t, rect in
                    model.open(.list(.filter(t.filter, kind: t.kind)), from: rect.map { PageOrigin(rect: $0, art: session.tiles.known(t.id), aspect: 0.68) })
                } card: { t, _, lit in
                    ArtTile(tile: t, art: session.tiles, width: sizes.tile, lit: lit)
                }
            }
        }
    }
}

/// A row of posters with its name, wherever one is shown: a page of rows, a title's page, a person's.
struct TitleRow: View {
    let model: AppModel
    let session: BrowseSession?
    let nav: CardNav
    let row: String
    let title: String
    var kicker: String?
    var addon: String?
    let items: [TitleRef]
    var ranked = false
    let sizes: CardSizes
    var first = false
    /// Said under a card in place of its year: the part someone played.
    var captions: [String: String] = [:]
    var all: (() -> Void)?
    var more: (() -> Void)?
    @Environment(\.cardLook) private var look

    var body: some View {
        let tall = look.height(poster: sizes.poster * 1.5)
        RowSlot(id: row, height: 22 + CardSizes.headGap + tall, first: first) {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: title, kicker: kicker, addon: addon, all: all)
                Strip(row: row, items: items, nav: nav, cell: ranked ? RankCard.cell(sizes.poster) : sizes.poster, height: tall, more: more) { t, rect in
                    model.open(t, from: rect.map { posterOrigin(t, $0) })
                } card: { t, i, lit in
                    Group {
                        if ranked {
                            RankCard(title: t, rank: i + 1, width: sizes.poster, lit: lit, watched: seen(t))
                        } else {
                            PosterCard(title: t, width: sizes.poster, lit: lit, watched: seen(t), caption: captions[t.id])
                        }
                    }
                    .contextMenu { if let session { TitleMenu(model: model, session: session, title: t) } }
                }
            }
        }
    }

    private func seen(_ t: TitleRef) -> Bool { session?.isWatched(t) ?? model.watchedFilms.contains(t.id) }

    private func posterOrigin(_ t: TitleRef, _ rect: CGRect) -> PageOrigin {
        // A Top 10 card's poster is its right part.
        let r = ranked ? CGRect(x: rect.maxX - sizes.poster, y: rect.minY, width: sizes.poster, height: rect.height) : rect
        return PageOrigin(rect: r, art: t.poster)
    }
}

/// The actions only ever differ in what these already say, so a row stays as it is when another
/// row of its page gets more titles.
extension TitleRow: @MainActor Equatable {
    static func == (a: TitleRow, b: TitleRow) -> Bool {
        a.row == b.row && a.items == b.items && a.title == b.title && a.kicker == b.kicker && a.addon == b.addon && a.ranked == b.ranked
            && a.sizes == b.sizes && a.first == b.first && a.captions == b.captions && (a.all == nil) == (b.all == nil) && (a.more == nil) == (b.more == nil)
            && a.nav === b.nav && a.session === b.session
    }
}

/// Posters in a grid that fills the page's width and goes on as its end nears.
struct TitleGridView: View {
    let model: AppModel
    let session: BrowseSession
    let nav: CardNav
    let row: String
    let items: [TitleRef]
    let sizes: CardSizes
    var loading = false
    var captions: [String: String] = [:]
    var more: (() -> Void)?
    @Environment(\.cardLook) private var look

    var body: some View {
        let w = sizes.gridPoster, tall = look.height(poster: w * 1.5)
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: CardSizes.gridGap, alignment: .top), count: sizes.columns), alignment: .leading, spacing: 24) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, t in
                CardButton(id: CardID(row: row, item: t.id), nav: nav, press: { rect in model.open(t, from: rect.map { PageOrigin(rect: $0, art: t.poster) }) }) { lit in
                    PosterCard(title: t, width: w, lit: lit, watched: session.isWatched(t), caption: captions[t.id])
                        .frame(height: tall, alignment: .top)
                        .contextMenu { TitleMenu(model: model, session: session, title: t) }
                }
                .onAppear { if i >= items.count - sizes.columns * 2 { more?() } }
            }
            if loading {
                // The rest of the last line and one more, so what comes takes places that are held.
                ForEach(0..<(sizes.columns * (items.isEmpty ? 3 : 2) - items.count % sizes.columns), id: \.self) { _ in CardPlaceholder(width: w, picture: w * 1.5) }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .id(row)
    }
}

/// Says what a TMDB key adds, once, where rows made without one stand (nudge.tsx).
struct KeyNote: View {
    @AppStorage("tmdbNoteClosed") private var closed = false

    var body: some View {
        if !closed {
            HStack(spacing: 14) {
                Image(systemName: "key").font(.system(size: 17)).foregroundStyle(Theme.inkMuted)
                VStack(alignment: .leading, spacing: 3) {
                    Text(tr("Add a TMDB key for the full Harbor")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                    Text(tr("These rows come from Cinemeta. With a free TMDB key you also get trending titles, what is in cinemas, people, and every genre in full. Add it in Settings."))
                        .font(Typeface.body).foregroundStyle(Theme.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 12)
                Button { withAnimation(Motion.quick) { closed = true } } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.inkSubtle).frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr("Dismiss"))
            }
            .padding(16)
            .background(Theme.surface, in: .rect(cornerRadius: Theme.panelRadius))
            .padding(.horizontal, Theme.pageInset)
            .transition(.opacity)
        }
    }
}

/// Why a page has nothing, and the way out of it.
struct FailureNote: View {
    let why: BrowseFailure
    let model: AppModel
    let retry: () -> Void

    var body: some View {
        switch why {
        case .noKey:
            PageNote(symbol: "key", title: tr("This page needs a TMDB key"), text: tr("It is free. Add one in Settings."))
        case .refused(401):
            PageNote(symbol: "key.slash", title: tr("TMDB didn't accept the key"), text: tr("Check it in Settings."), action: (tr("Try again"), retry))
        default:
            PageNote(symbol: "wifi.exclamationmark", title: tr("Couldn't load this page"), text: tr("Check your connection and try again."), action: (tr("Try again"), retry))
        }
    }
}

/// Opens a title picked at random from what the page shows (surprise-me.tsx).
private struct SurpriseButton: View {
    let model: AppModel
    let feed: FeedModel

    var body: some View {
        Button {
            guard let t = feed.rows.flatMap(\.items).randomElement() else { return }
            model.open(t)
        } label: { Label(tr("Surprise me"), systemImage: "dice") }
            .buttonStyle(OnArtButton())
    }
}
