import HarborKit
import SwiftUI

/// Movies, Shows and Anime: the big picture, then rows; narrowed, one grid.
struct FeedPage: View {
    let place: Place
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let b = app.browse { FeedRows(session: b, place: place, feed: b.feed(place)).id(ObjectIdentifier(b)) } else { WaitingPage() }
        }
        .navigationTitle(app.sidebar.all.first { $0.place == place }?.title ?? place.title).navigationBarTitleDisplayMode(.large)
    }
}

/// A place's rows in the profile's order. A child's Home is one as well.
struct FeedRows: View {
    let session: BrowseSession
    let place: Place
    let given: FeedModel
    @Environment(AppModel.self) private var app
    /// Made when the page was pulled down.
    @State private var anew: FeedModel?
    @State private var height: CGFloat = 860
    @State private var state = FilterState()
    @State private var asks = false
    @State private var narrowed: Narrowed?

    init(session: BrowseSession, place: Place, feed: FeedModel) { self.session = session; self.place = place; given = feed }

    private var feed: FeedModel { anew ?? given }
    private var kinds: [String] { switch place { case .movies: ["movie"]; case .shows: ["tv"]; default: ["tv", "movie"] } }
    private var offer: FilterOffer? {
        guard place != .kids, !session.isKid, session.hasKey else { return nil }
        // Every anime is filed under animation.
        return FilterOffer(kinds: kinds, genres: FilterOffer.genres(kinds).filter { place != .anime || $0 != "Animation" }, years: true, services: session.browsing.services)
    }

    /// What was left part-way of this kind, over the page's own rows.
    private var kind: ContinueKind? { switch place { case .kids: .all; case .shows: .shows; case .anime: .anime; default: nil } }
    private var going: [ContinueItem] { kind.map(app.continueWatching) ?? [] }

    var body: some View {
        let look = place == .kids ? PageRows() : app.pageRows(place)
        let grid = narrowed.flatMap { $0.grid != nil || $0.waits ? $0 : nil }
        let art = grid == nil && !feed.hero.isEmpty && feed.state == .ready
        let shown = FeedOrder.shown(feed.rows, look), all = session.isKid ? nil : FeedOrder.seeAll(shown.map { ($0.key, $0.isTen, FeedShelf.opens($0)) })
        ScrollView {
            // The big picture isn't among the lazy rows: made again on the way back up, it cost a frame.
            VStack(alignment: .leading, spacing: Theme.rows) {
                if art { HeroPager(titles: feed.hero, height: heroHeight(height), covered: asks, hangs: true) }
                LazyVStack(alignment: .leading, spacing: Theme.rows) {
                    if let grid { GridView(id: "grid", grid: grid.waits ? nil : grid.grid) } else {
                        if let kind, !going.isEmpty {
                            let title = place == .shows ? tr("Pick up where you left off") : tr("Continue Watching")
                            if session.isKid { ContinueShelf(kind: kind, title: title) } else { ContinueLead(kind: kind, title: title) }
                        }
                        if place == .anime, !session.picks.items.isEmpty {
                            let picks = session.picks
                            TitleShelf(id: AnimePicksModel.row, title: tr("Top Picks for You"), items: picks.items, deck: DeckSource(row: AnimePicksModel.row, titles: { picks.items }))
                        }
                        if feed.state == .ready { RowGaps(feed: feed, height: height * 0.7) }
                        ForEach(shown) { row in
                            VStack(spacing: 14) {
                                FeedShelf(row: row, name: look.renamed[row.key], place: place, feed: feed)
                                if row.key == all { SeeAllButton(title: row.called(look.renamed[row.key] ?? row.title)) { app.open(.list(.row(place, key: row.key, title: look.renamed[row.key] ?? row.title))) } }
                            }
                        }
                        foot
                    }
                }
            }
            .padding(.top, art ? 0 : 8).padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: art ? .top : []).scrollIndicators(.hidden)
        .background(alignment: .top) { SearchGlow(colour: app.active?.color).ignoresSafeArea() }
        .background(Theme.canvas).holdsStill()
        .bareTop(art, until: height * 0.22)
        .onGeometryChange(for: CGFloat.self) { $0.size.height + $0.safeAreaInsets.top + $0.safeAreaInsets.bottom } action: { height = $0 }
        .modifier(OffersFilter(state: $state, offer: offer, open: $asks))
        .animation(Motion.quick, value: feed.state)
        .pullsAnew(place, session, art: art) { anew = $0 }
        .task {
            feed.start()
            if narrowed == nil {
                let browsing = session.browsing, kinds = kinds, anime = place == .anime
                narrowed = Narrowed { GridModel(browsing.grid($0.wish(kinds, anime: anime))) }
            }
        }
        .task(id: going.map(\.videoId)) { await app.extras.continued.learn(going) }
        .onChange(of: state) { narrowed?.follow(state) }
        .onChange(of: FeedRows.Known(feed), initial: true) { session.cards.take(feed.rows) }
        .onChange(of: feed.state == .ready, initial: true) { _, ready in if ready, place == .anime { session.picks.load(app, hero: feed.hero) } }
        .onChange(of: Reach.shared.on) { _, on in if on, feed.state != .ready || feed.missing > 0 { feed.retry() } }
    }

    /// Which rows the cards were told of.
    struct Known: Equatable {
        let feed: ObjectIdentifier, count: Int
        @MainActor init(_ f: FeedModel) { feed = ObjectIdentifier(f); count = f.rows.count }
    }

    @ViewBuilder private var foot: some View {
        switch feed.state {
        case .loading: ForEach(0..<4, id: \.self) { _ in ShelfWaiting(title: nil) }
        case .failed(let why): Failed(why: why, retry: feed.retry).frame(minHeight: height * 0.7)
        case .empty: Nothing(symbol: "film.stack", title: tr("Nothing to show yet"), text: session.isKid ? nil : tr("Install an addon with catalogs, or add a TMDB key in Settings.")).frame(minHeight: height * 0.7)
        case .ready where feed.missing > 0 && FeedOrder.gaps(feed.rows) == .each: MissingRows(retry: feed.retry)
        case .ready: EmptyView()
        }
    }
}

extension BrowseSession {
    /// The place's rows asked for from the start. What is there stays until the new ones have answered, and each
    /// row of it also where that one couldn't be had.
    func renew(_ place: Place, _ make: (() -> FeedModel)? = nil) async -> FeedModel {
        await browsing.tmdb.forget()
        let next = make?() ?? made(place), old = feeds[place]
        if let old { await next.follows(old) }
        next.start()
        for await whole in Observations({ next.settled }) where whole { break }
        if next.gotNothing, let old, old.state == .ready { next.stop(); return old }
        old?.stop()
        feeds[place] = next
        return next
    }
}

private struct PullsAnew: ViewModifier {
    let place: Place
    let session: BrowseSession
    let art: Bool
    let take: (FeedModel) -> Void
    @Environment(AppModel.self) private var app

    func body(content: Content) -> some View {
        content.pulls(art: art) {
            // In a task of its own: the page is drawn anew meanwhile, which would end this one.
            await Task {
                async let home: Void = { @MainActor in if place == .kids { await app.homeAgain() } }()
                let old = session.feeds[place], next = await session.renew(place)
                if next === old { app.say(tr("Couldn't load this page"), Reach.shared.on ? "wifi.exclamationmark" : "wifi.slash") } else { withAnimation(Motion.screen) { take(next) } }
                await home
            }.value
        }
    }
}
extension View {
    /// Pulled down, a page of rows is asked for from the start.
    func pullsAnew(_ place: Place, _ session: BrowseSession, art: Bool = false, _ take: @escaping (FeedModel) -> Void) -> some View { modifier(PullsAnew(place: place, session: session, art: art, take: take)) }
}

/// Over the rows: that most of them, or all, didn't come.
struct RowGaps: View {
    let feed: FeedModel
    let height: CGFloat
    var body: some View {
        switch FeedOrder.gaps(feed.rows) {
        case .each: EmptyView()
        case .once: MissingRows(retry: feed.retry)
        case .all: Failed(why: .unreachable, retry: feed.retry).frame(minHeight: height)
        }
    }
}

/// Some of a page's rows didn't come: said once.
struct MissingRows: View {
    let retry: () -> Void
    var body: some View { Missing(words: tr("Some rows couldn't be loaded."), retry: retry) }
}

/// A page's row, or in its place that it couldn't be had.
struct FeedShelf: View {
    let row: FeedModel.Row
    /// What the profile calls it.
    var name: String?
    let place: Place
    let feed: FeedModel
    @Environment(AppModel.self) private var app

    /// Whether there is more of it than the row shows.
    static func opens(_ row: FeedModel.Row) -> Bool { row.key != "awards" && (row.hasMore || row.items.count > 6) }

    /// The row's titles for the swipeable cards, as they are when asked.
    private var deck: DeckSource {
        let feed = feed, key = row.key, items = row.shown
        var more: (@MainActor () -> Void)?
        if !row.isTen { more = { feed.more(key) } }
        return DeckSource(row: key, titles: { feed.rows.first { $0.key == key }?.shown ?? items }, goesOn: more)
    }

    var body: some View {
        let title = row.called(name ?? row.title)
        if row.failed {
            VStack(alignment: .leading, spacing: 10) {
                ShelfHead(title: title)
                HStack(spacing: 12) {
                    Text(tr("Could not load {name}. Try again.", ["name": name ?? row.title])).font(.subheadline).foregroundStyle(Theme.inkMuted)
                    Spacer(minLength: 0)
                    if row.retrying { ProgressView().frame(minHeight: 44) } else { Button(tr("common.retry")) { feed.retry(row.key) }.buttonStyle(.glass).controlSize(.large) }
                }
                .padding(.horizontal, Theme.inset)
            }
        } else {
            TitleShelf(id: row.key, title: title, note: row.addon, items: row.shown, ranked: row.isTen,
                       more: Self.opens(row) ? { app.open(.list(.row(place, key: row.key, title: name ?? row.title))) } : nil, goesOn: row.isTen ? nil : { feed.more(row.key) },
                       deck: deck)
        }
    }
}

enum FeedOrder {
    /// Whether rows that didn't come say so each in its place, or, where most of them didn't, once for the page.
    enum Gaps { case each, once, all }
    static func gaps(failed: Int, came: Int) -> Gaps { failed <= came ? .each : came > 0 ? .once : .all }
    static func gaps(_ rows: [FeedModel.Row]) -> Gaps { gaps(failed: rows.count(where: \.failed), came: rows.count { !$0.items.isEmpty }) }
    static func there(_ rows: [FeedModel.Row]) -> [FeedModel.Row] {
        let each = gaps(rows) == .each
        return rows.filter { !$0.items.isEmpty || each && $0.failed }
    }

    /// The row that has "See all" under it: the first unnumbered one with more to it.
    static func seeAll(_ rows: [(key: String, ten: Bool, more: Bool)]) -> String? { rows.first { !$0.ten && $0.more }?.key }

    /// The page's rows as the profile arranged them; one that came back empty isn't there.
    static func shown(_ rows: [FeedModel.Row], _ look: PageRows) -> [FeedModel.Row] {
        let rows = there(rows)
        guard look.changed else { return rows }
        let by = Dictionary(rows.map { ($0.key, $0) }) { a, _ in a }
        return keys(rows.map(\.key), look).compactMap { by[$0] }
    }

    static func keys(_ all: [String], _ look: PageRows) -> [String] {
        let mine = look.splitting(among: all), hidden = Set(mine.hidden)
        return mine.ordered(all).filter { !hidden.contains($0) }
    }
}
