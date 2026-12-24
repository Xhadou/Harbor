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
    private enum Extra: String {
        case again, genres, queue, nyt, languages, collections, critics, studios, awards, canon, networks, countries, registry, people

        /// What an arrangement calls it (discover.tsx, anime.tsx).
        var key: String { switch self { case .again: "continueWatching"; case .nyt: "special:nyt-tv"; case .registry: "special:film-registry"; default: "special:\(rawValue)" } }

        @MainActor var name: String {
            switch self {
            case .again: tr("Continue Watching")
            case .genres: tr("Browse by Genre")
            case .queue: tr("Your Discovery Queue")
            case .languages: tr("Browse by Language")
            case .collections: tr("Collections")
            case .critics: tr("Critics' Pick")
            case .studios: tr("Top studios")
            case .awards: tr("Browse by Award")
            case .canon: tr("The canon")
            case .networks: tr("Top networks")
            case .countries: tr("Browse by Country")
            case .nyt, .registry: ""
            case .people: tr("Top People")
            }
        }
    }

    private enum Section: Identifiable {
        case row(FeedModel.Row)
        case extra(Extra)
        var id: String { switch self { case .row(let r): r.key; case .extra(let e): "extra-\(e.rawValue)" } }
        var key: String { switch self { case .row(let r): r.key; case .extra(let e): e.key } }
    }

    private func name(_ s: Section) -> String {
        switch s {
        case .row(let r): r.called(r.title)
        case .extra(.nyt): extras.rows.first?.shownTitle ?? ""
        case .extra(.registry): extras.rows.last?.shownTitle ?? ""
        case .extra(let e): e.name
        }
    }

    private static let featured = "section-featured", surprise = "section-surprise"
    private var arranging: Bool { model.center.arranging == place }
    private var look: PageRows { place == .kids || session.isKid ? PageRows() : model.pageRows(place) }

    private var sections: [Section] {
        let look = look, all = made
        guard look.changed else { return all }
        let keys = all.map(\.key), mine = look.splitting(among: keys), hidden = Set(mine.hidden)
        let by = Dictionary(all.map { ($0.key, $0) }) { a, _ in a }
        return mine.ordered(keys).compactMap { hidden.contains($0) ? nil : by[$0] }
    }

    /// The page as made, before the profile's own order.
    private var made: [Section] {
        var out = feed.rows.map(Section.row)
        if place == .anime, !ContinueRow.line(model, .anime).items.isEmpty { out.insert(.extra(.again), at: 0) }
        guard place == .discover, !out.isEmpty else { return out }
        let places: [(Int, Extra)] = [
            (1, .genres), (2, .queue), (3, .nyt), (3, .languages), (3, .collections), (4, .critics), (4, .studios), (5, .awards), (5, .canon), (5, .networks), (6, .countries), (6, .registry), (9, .people),
        ]
        // From the last one up, so each place still counts rows of titles.
        for (at, e) in places.reversed() where has(e) { out.insert(.extra(e), at: min(at, out.count)) }
        return out
    }

    private var extras: DiscoverModel { session.extras }

    private func has(_ e: Extra) -> Bool {
        switch e {
        case .again: false
        case .genres: true
        case .queue: extras.queue.loading || !extras.queue.items.isEmpty
        case .nyt: extras.rows.first != nil
        case .registry: extras.rows.count > 1
        case .awards: !extras.awards.isEmpty
        case .canon: !extras.shelf.isEmpty
        case .critics: session.hasKey && extras.pick != .some(nil)
        case .studios: session.hasKey && !extras.studios.isEmpty
        case .networks: session.hasKey && !extras.networks.isEmpty
        case .languages, .collections, .countries, .people: session.hasKey
        }
    }

    var body: some View {
        let sizes = CardSizes(width: viewport.width, windowWidth: windowWidth)
        let height = heroHeight(viewport.height)
        let sails = sails
        let sections = sections, all = made, keys = all.map(\.key), look = look.splitting(among: keys)
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 44) {
                    if viewport.width > 0 {
                        head(height, look)
                        if surprises { SurpriseRow(model: model, session: session, feed: feed, nav: nav, width: viewport.width, hide: arranging ? { hides(Self.surprise) } : nil).transition(.opacity) }
                        if sails.count >= VoyageCard.fewest {
                            VoyageCard(model: model, desk: voyage, nav: nav, pool: sails, width: viewport.width).zIndex(1).transition(.opacity)
                                .onChange(of: voyage.isOpen) { _, open in if open { brings(proxy) } }
                        }
                        if place == .anime { NewsBand(desk: model.extras.greetings) }
                        if place == .anime, !session.picks.items.isEmpty {
                            TitleRow(model: model, session: session, nav: nav, row: AnimePicksModel.row, title: tr("Top Picks for You"), items: session.picks.items, sizes: sizes, first: true).equatable().transition(.opacity)
                        }
                        if place == .kids { ContinueRow(model: model, nav: nav, sizes: sizes) }
                        if !session.hasKey, !session.isKid, place != .anime, feed.state == .ready { KeyNote() }
                        if place == .shows { ContinueRow(model: model, nav: nav, sizes: sizes, kind: .shows) }
                        ForEach(Array(sections.enumerated()), id: \.element.id) { i, s in
                            Group {
                                switch s {
                                case .row(let row): titles(row, sizes, first: i < 2)
                                case .extra(let e): extra(e, sizes)
                                }
                            }
                            .environment(\.rowName, look.renamed[s.key].map { n in if case .row(let r) = s { r.called(n) } else { n } })
                            .environment(\.rowTools, arranging ? AnyView(PageRowTools(model: model, nav: nav, place: place, key: s.key, name: name(s), shown: sections.map(\.key), all: keys)) : nil)
                        }
                        if place == .kids, feed.state == .ready { FactsTile(model: model, nav: nav, width: viewport.width) }
                        foot
                        if feed.state == .ready, !session.isKid, place != .kids { arrange(all, keys, look) }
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
        .cardKeys(nav, focused: $focused, when: model.pages.isEmpty && voyage.launch == nil, model: model, escape: place == .discover && voyage.isOpen ? { voyage.close() } : nil)
        .onAppear {
            if place == .discover { voyage.enter() }
            feed.start()
            nav.lines = lines
            nav.onDwell = { id in if let t = title(id) { session.rested(on: t) } }
        }
        .onChange(of: feed.rows.count, initial: true) { nav.lines = lines; session.cards.take(feed.rows) }
        .onChange(of: feed.state == .ready, initial: true) { _, ready in if ready, place == .discover { extras.start(hero: feed.hero) } else if ready, place == .anime { session.picks.load(model, hero: feed.hero) } }
    }

    private func title(_ id: CardID) -> TitleRef? { (id.row == AnimePicksModel.row ? session.picks.items : feed.rows.first { $0.key == id.row }?.items ?? []).first { $0.id == id.item } }

    private var lines: () -> [CardNav.Line] {
        { [self] in
            var out: [CardNav.Line] = []
            if !feed.hero.isEmpty, !look.hidden.contains(Self.featured) { out.append(.init(row: HeroView.row, items: HeroView.buttons)) }
            if surprises { out.append(SurpriseRow.line) }
            if sails.count >= VoyageCard.fewest { out += VoyageCard.lines(voyage, viewport.width - Theme.pageInset * 2) }
            if place == .anime { out.append(.init(row: AnimePicksModel.row, items: session.picks.items.map(\.id))) }
            if place == .kids { out.append(ContinueRow.line(model)) }
            if place == .shows { out.append(ContinueRow.line(model, .shows)) }
            for s in sections {
                if arranging { out.append(ArrangeTools.line(s.key)) }
                switch s {
                case .row(let r): out.append(.init(row: r.key, items: r.failed ? [FailedRow.item] : r.shown.map(\.id)))
                case .extra(.again): out.append(ContinueRow.line(model, .anime))
                case .extra(let e): out.append(.init(row: (e == .nyt ? extras.rows.first : e == .registry ? extras.rows.last : nil).map(CuratedRow.id) ?? s.id, items: extraIds(e)))
                }
            }
            if place == .kids, feed.state == .ready { out.append(.init(row: FactsTile.row, items: ["open"])) }
            if feed.state == .ready, !session.isKid, place != .kids {
                let look = look, keys = parts.map(\.key) + made.map(\.key)
                out += ArrangeFoot.lines(on: arranging, hidden: keys.filter(look.splitting(among: keys).hidden.contains), changed: look.changed)
            }
            return out
        }
    }

    // MARK: Parts

    /// What of Discover's top can be taken off the page.
    private var parts: [(key: String, name: String)] {
        place == .discover ? [(key: Self.featured, name: tr("Featured & Recommended")), (key: Self.surprise, name: tr("Can't decide?"))] : []
    }

    private func arrange(_ all: [Section], _ keys: [String], _ look: PageRows) -> some View {
        ArrangeFoot(nav: nav, on: arranging, begin: place == .anime ? tr("Customize anime") : tr("Customize page"),
                           hidden: (parts + all.map { ($0.key, look.renamed[$0.key] ?? name($0)) }).filter { look.hidden.contains($0.key) }, changed: look.changed) {
            withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { model.center.arranging = arranging ? nil : place }
        } reset: {
            model.arrangePage(place, among: keys) { _ in PageRows() }
        } show: { key in
            model.arrangePage(place, among: keys) { $0.showing(key, true) }
        }
    }

    /// Takes one of Discover's own parts off the page.
    private func hides(_ key: String) { model.arrangePage(place, among: made.map(\.key)) { $0.showing(key, false) } }

    /// "Can't decide?" stands under the big picture once there is something to pick from.
    private var surprises: Bool { place == .discover && feed.state == .ready && !look.hidden.contains(Self.surprise) && !feed.rows.isEmpty }

    private var voyage: VoyageDesk { model.extras.voyage }

    /// What sails past on the voyages' card; with too few there is none, nor while the page is arranged.
    private var sails: [TitleRef] {
        place == .discover && feed.state == .ready && !arranging && !session.isKid ? VoyageCard.pool(feed, pick: extras.pick.flatMap { $0 }) : []
    }

    /// The opened card's top, where it would stand too high or too low to be used.
    private func brings(_ proxy: ScrollViewProxy) {
        guard let r = nav.frames[CardID(row: VoyageCard.row, item: "open").key], r.minY < 80 || r.minY > viewport.height - 460 else { return }
        withAnimation(Motion.pick(Motion.open, reduce: model.reduceMotion)) { proxy.scrollTo(VoyageCard.row, anchor: UnitPoint(x: 0.5, y: 0.14)) }
    }

    @ViewBuilder private func head(_ height: CGFloat, _ look: PageRows) -> some View {
        if feed.state == .loading {
            Color.clear.frame(height: height)
        } else if feed.hero.isEmpty || look.hidden.contains(Self.featured) {
            PageHeading(title: place.title).id("top").transition(.opacity)
        } else {
            HeroView(model: model, items: feed.hero, height: height, nav: nav)
                .overlay(alignment: .topTrailing) {
                    HStack(spacing: 10) {
                        if place == .discover, arranging {
                            Button(tr("Featured & Recommended"), systemImage: "eye.slash") { hides(Self.featured) }.buttonStyle(OnArtButton()).help(tr("Hide row"))
                        } else if place == .anime { TuneButton(model: model) }
                    }
                    .padding(.top, 60).padding(.trailing, Theme.pageInset)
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

    @ViewBuilder private func titles(_ row: FeedModel.Row, _ sizes: CardSizes, first: Bool) -> some View {
        if row.failed {
            FailedRow(row: row, nav: nav) { feed.retry(row.key) }.id(row.key).transition(.opacity)
        } else {
            TitleRow(model: model, session: session, nav: nav, row: row.key, title: row.called(row.title), kicker: row.kicker, addon: row.addon, items: row.shown,
                     ranked: row.isTen, sizes: sizes, first: first,
                     all: row.key != "awards" && (row.hasMore || row.items.count > 12) ? { model.open(.list(.row(place, key: row.key, title: row.title))) } : nil,
                     more: row.isTen ? nil : { feed.more(row.key) })
                .equatable()
                .transition(.opacity)
        }
    }

    // MARK: Discover's tiles

    private func extraIds(_ e: Extra) -> [String] {
        switch e {
        case .again: ContinueRow.line(model, .anime).items
        case .genres: Genres.movie.map(\.name)
        case .languages: TileList.languages.map(\.id)
        case .countries: TileList.countries.map(\.id)
        case .studios: extras.studios.map(\.id)
        case .networks: extras.networks.map(\.id)
        case .queue: ["open"]
        case .critics: CriticsPickRow.items(extras)
        case .awards: extras.awards.map(\.id)
        case .canon: extras.shelf.map(\.id)
        case .nyt, .registry: (e == .nyt ? extras.rows.first : extras.rows.last)?.head.map(\.id) ?? []
        case .collections: session.sagas.front.map(\.id)
        case .people: session.ranks.front.map(\.id)
        }
    }

    @ViewBuilder private func extra(_ e: Extra, _ sizes: CardSizes) -> some View {
        switch e {
        case .again: ContinueRow(model: model, nav: nav, sizes: sizes, kind: .anime)
        case .genres: tiles(e, tr("Browse by Genre"), TileList.genres, sizes)
        case .languages: tiles(e, tr("Browse by Language"), TileList.languages, sizes)
        case .countries: tiles(e, tr("Browse by Country"), TileList.countries, sizes)
        case .studios: brands(e, tr("Top studios"), extras.studios, .studio, sizes)
        case .networks: brands(e, tr("Top networks"), extras.networks, .network, sizes)
        case .nyt: if let l = extras.rows.first { CuratedRow(model: model, session: session, nav: nav, list: l, sizes: sizes) }
        case .registry: if let l = extras.rows.last { CuratedRow(model: model, session: session, nav: nav, list: l, sizes: sizes) }
        case .queue:
            RowSlot(id: QueueBanner.row, height: 22 + CardSizes.headGap + QueueBanner.height(viewport.width)) { QueueBanner(model: model, nav: nav, queue: extras.queue, width: viewport.width) }
        case .critics:
            RowSlot(id: CriticsPickRow.row, height: 22 + CardSizes.headGap + CriticsPickRow.height) { CriticsPickRow(model: model, session: session, nav: nav, extras: extras, width: viewport.width) }
        case .awards:
            plain(e, tr("Browse by Award"), extras.awards, sizes) { a, rect in model.open(.award(a), from: rect) } card: { a, lit in AwardTile(award: a, width: sizes.tile, lit: lit) }
        case .canon:
            plain(e, tr("The canon"), extras.shelf, sizes) { l, rect in model.open(.curated(l.id), from: rect) } card: { l, lit in CanonTile(list: l, width: sizes.tile, lit: lit) }
        case .collections:
            SagaRow(model: model, session: session, nav: nav, row: "extra-\(e.rawValue)", sizes: sizes)
        case .people:
            let id = "extra-\(e.rawValue)", ranks = session.ranks
            RowSlot(id: id, height: 22 + CardSizes.headGap + sizes.person + 10 + CardSizes.words) {
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    RowHeading(title: tr("Top People"), all: { model.open(.people) }, over: (nav, id))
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

    private func brands(_ e: Extra, _ title: String, _ list: [Brand], _ kind: Brand.Kind, _ sizes: CardSizes) -> some View {
        plain(e, title, list, sizes, all: { model.open(.brands(kind)) }) { b, rect in model.open(.list(.brand(b)), from: rect) } card: { b, lit in BrandTile(brand: b, width: sizes.tile, lit: lit) }
    }

    /// A row of tiles that grow into a page.
    private func plain<Item: Identifiable & Equatable>(_ e: Extra, _ title: String, _ list: [Item], _ sizes: CardSizes, all: (() -> Void)? = nil,
                                                       press: @escaping (Item, PageOrigin?) -> Void, @ViewBuilder card: @escaping (Item, Bool) -> some View) -> some View where Item.ID == String {
        let id = "extra-\(e.rawValue)", height = TriptychTile<EmptyView>.height(sizes.tile)
        return RowSlot(id: id, height: 22 + CardSizes.headGap + height) {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: title, all: all, over: (nav, id))
                Strip(row: id, items: list, nav: nav, cell: sizes.tile, height: height) { i, rect in press(i, rect.map { PageOrigin(rect: $0, art: nil, aspect: 0.8) }) } card: { i, _, lit in card(i, lit) }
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

/// Where a row would be that couldn't be loaded (anime-row-status.tsx): its name, and another try at it alone.
private struct FailedRow: View {
    let row: FeedModel.Row
    let nav: CardNav
    let retry: () -> Void
    static let item = "retry"
    @Environment(\.rowName) private var own

    var body: some View {
        VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: row.title)
            HStack(spacing: 12) {
                if row.retrying { ProgressView().controlSize(.small) }
                Text(row.retrying ? tr("Loading...") : tr("Could not load {name}. Try again.", ["name": own ?? row.title])).font(Typeface.body).foregroundStyle(Theme.inkMuted)
                if !row.retrying {
                    Button(tr("common.retry"), systemImage: "arrow.clockwise", action: retry).buttonStyle(PillButton())
                        .reached(nav, CardID(row: row.key, item: Self.item), retry)
                }
            }
            .frame(minHeight: 34)
            .padding(.horizontal, Theme.pageInset)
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
    /// Said on a card's picture: its place in a list.
    var badges: [String: String] = [:]
    /// The same at the picture's other corner: "Upcoming".
    var corners: [String: String] = [:]
    /// Said while the pointer rests on a card.
    var hints: [String: String] = [:]
    /// Whom the row is about, on a card of their own before the others.
    var about: RowPerson?
    var all: (() -> Void)?
    var more: (() -> Void)?
    @Environment(\.cardLook) private var look

    var body: some View {
        let wide = look.wide && !ranked, cell = wide ? sizes.wide : ranked ? RankCard.cell(sizes.poster) : sizes.poster
        let tall = look.height(poster: wide ? (sizes.wide * 9 / 16).rounded() : sizes.poster * 1.5)
        let opened = look.previews && !wide && !ranked && session?.isKid == false ? CGFloat(CardPreviewRules.width(posterHeight: Double(sizes.poster * 1.5))) : nil
        RowSlot(id: row, height: 22 + CardSizes.headGap + tall, first: first) {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: title, kicker: kicker, addon: addon, all: all, over: (nav, row))
                Strip(row: row, items: (about.map { [$0.card] } ?? []) + items, nav: nav, cell: cell, height: tall, more: more, opens: opened, lead: about == nil || wide ? nil : cell * 2 + Theme.rowGap) { t, rect in
                    if let about, t.id == about.card.id { about.open(rect) } else { model.open(t, from: rect.map { posterOrigin(t, $0) }) }
                } card: { t, i, lit in
                    Group {
                        if let about, t.id == about.card.id {
                            RowPersonCard(person: about, width: wide ? cell : cell * 2 + Theme.rowGap, height: wide ? (cell * 9 / 16).rounded() : cell * 1.5, lit: lit)
                        } else if ranked {
                            RankCard(title: t, rank: i + 1, width: sizes.poster, lit: lit, watched: seen(t))
                        } else if wide {
                            WideTitleCard(title: t, width: sizes.wide, lit: lit, watched: seen(t), caption: captions[t.id], badge: badges[t.id], corner: corners[t.id])
                        } else {
                            PosterCard(title: t, width: sizes.poster, lit: lit, watched: seen(t), caption: captions[t.id], badge: badges[t.id], corner: corners[t.id],
                                       preview: opened.flatMap { nav.previews.open == CardID(row: row, item: t.id) ? .init(nav.previews, width: $0) : nil })
                        }
                    }
                    .modifier(TitleMenuOf(model: model, session: t.id == about?.card.id ? nil : session, title: t))
                    .modifier(Hint(text: hints[t.id]))
                }
                .onChange(of: opened == nil ? [] : items, initial: true) { _, list in nav.previews.model = model; nav.previews.rows[row] = list }
                .onDisappear { if nav.previews.open?.row == row { nav.previews.stop() } }
            }
        }
    }

    private func seen(_ t: TitleRef) -> Bool { session?.isWatched(t) ?? model.watchedFilms.contains(t.id) }

    private func posterOrigin(_ t: TitleRef, _ rect: CGRect) -> PageOrigin {
        if look.wide, !ranked { return PageOrigin(rect: rect, art: t.backdrop, aspect: 9 / 16) }
        if nav.previews.open == CardID(row: row, item: t.id) { nav.previews.stop(); return PageOrigin(rect: rect, art: t.backdrop, aspect: 9 / 16) }
        // A Top 10 card's poster is its right part.
        let r = ranked ? CGRect(x: rect.maxX - sizes.poster, y: rect.minY, width: sizes.poster, height: rect.height) : rect
        return PageOrigin(rect: r, art: t.poster)
    }
}

private struct TitleMenuOf: ViewModifier {
    let model: AppModel
    let session: BrowseSession?
    let title: TitleRef
    func body(content: Content) -> some View { if let session { content.panelMenu { TitleMenu(model: model, session: session, title: title) } } else { content } }
}

private struct Hint: ViewModifier {
    let text: String?
    func body(content: Content) -> some View { if let text { content.help(text) } else { content } }
}

/// The actions only ever differ in what these already say, so a row stays as it is when another
/// row of its page gets more titles.
extension TitleRow: @MainActor Equatable {
    static func == (a: TitleRow, b: TitleRow) -> Bool {
        a.row == b.row && a.items == b.items && a.title == b.title && a.kicker == b.kicker && a.addon == b.addon && a.ranked == b.ranked
            && a.sizes == b.sizes && a.first == b.first && a.captions == b.captions && a.badges == b.badges && a.corners == b.corners && a.hints == b.hints && a.about == b.about && (a.all == nil) == (b.all == nil) && (a.more == nil) == (b.more == nil)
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
    var badges: [String: String] = [:]
    var more: (() -> Void)?
    @Environment(\.cardLook) private var look

    var body: some View {
        let w = sizes.gridPoster, tall = look.height(poster: w * 1.5)
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: CardSizes.gridGap, alignment: .top), count: sizes.columns), alignment: .leading, spacing: 24) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, t in
                CardButton(id: CardID(row: row, item: t.id), nav: nav, press: { rect in model.open(t, from: rect.map { PageOrigin(rect: $0, art: t.poster) }) }) { lit in
                    PosterCard(title: t, width: w, lit: lit, watched: session.isWatched(t), caption: captions[t.id], badge: badges[t.id])
                        .frame(height: tall, alignment: .top)
                        .panelMenu { TitleMenu(model: model, session: session, title: t) }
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
