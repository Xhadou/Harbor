import HarborKit
import SwiftUI

/// All of one thing: a genre, a studio, a country, or a row of another page in full.
struct GridPage: View {
    let list: ListPage
    @Environment(AppModel.self) private var app

    var body: some View {
        if let b = app.browse {
            switch list {
            // Another session is another page: its rows are asked for again.
            case .filter(let filter, let kind): FilterPage(session: b, held: app.heldTitles, filter: filter, kind: kind).id(HeldPage(b, app.heldTitles))
            case .row(let place, let key, let title): RowPage(feed: b.feed(place), key: key, title: title).id(ObjectIdentifier(b))
            case .catalogue(let c, let genre): CataloguePage(catalogue: c, genre: genre)
            case .home(OwnList.episodes, let title):
                OwnListPage(title: title, empty: app.newEpisodes.isEmpty) { w in
                    if let first = app.newEpisodes.first { NewEpisodeCard(episode: first, width: w) }
                    ForEach(app.newEpisodes.dropFirst()) { EpisodeLine(episode: $0) }
                }
            case .home(OwnList.services, let title): ServicesPage(title: title, services: b.browsing.services)
            case .home(let key, let title):
                if let kind = OwnList.again(key) {
                    let items = app.continueWatching(kind)
                    OwnListPage(title: title, empty: items.isEmpty) { w in
                        if let first = items.first { ContinueCard(item: first, width: w, ratio: 0.54).id(first.videoId) }
                        ForEach(items.dropFirst(), id: \.videoId) { ContinueLine(item: $0) }
                    }
                } else { HomeRowPage(key: key, title: title) }
            }
        } else { WaitingPage() }
    }
}

/// A list down a page, however it is got: its titles, or why there are none.
struct GridView: View {
    let id: String
    let grid: GridModel?
    var notes: [String: String] = [:]
    /// The first title large, and a tap deals the swipeable cards.
    var featured = false

    var body: some View {
        if let grid {
            if let why = grid.failure, grid.items.isEmpty { Failed(why: why, retry: grid.more).frame(minHeight: 420) }
            else if grid.done, grid.items.isEmpty { Nothing(symbol: "film.stack", title: tr("Nothing here yet."), text: tr("Nothing matches. Try something else.")).frame(minHeight: 420) }
            else { wall(grid).animation(Motion.quick, value: grid.stuck).task { if grid.items.isEmpty { grid.more() } } }
        } else { TitleWall(id: id, items: [], going: true) }
    }

    @ViewBuilder private func wall(_ grid: GridModel) -> some View {
        if featured { HeadedWall(id: id, items: grid.items, latest: { grid.items }, going: !grid.done, stuck: grid.stuck, notes: notes, goesOn: grid.more) }
        else { TitleWall(id: id, items: grid.items, going: !grid.done, stuck: grid.stuck, notes: notes, goesOn: grid.more) }
    }
}

/// A wall's first title is shown large only where there are posters enough to follow it.
enum WallHead {
    static func feature(_ items: [TitleRef], child: Bool = false) -> (head: TitleRef?, rest: [TitleRef]) {
        !child && items.count >= 4 ? (items[0], Array(items.dropFirst())) : (nil, items)
    }
}

/// A "see all" wall: its first title large, the rest as posters, each opening the swipeable cards.
struct HeadedWall: View {
    @Environment(AppModel.self) private var app
    let id: String
    let items: [TitleRef]
    /// The titles as they are when the cards ask.
    let latest: @MainActor () -> [TitleRef]
    var going = false
    var stuck = false
    var notes: [String: String] = [:]
    var goesOn: (@MainActor () -> Void)?

    var body: some View {
        let split = WallHead.feature(items, child: app.active?.kid == true || app.browse?.isKid == true), deck = DeckSource(row: id, titles: latest, goesOn: going ? goesOn : nil)
        VStack(spacing: 18) {
            if let head = split.head { FeatureCard(title: head, row: "\(id)-head", deck: deck).id(head.id).transition(.opacity) }
            TitleWall(id: id, items: split.rest, going: going, stuck: stuck, notes: notes, goesOn: goesOn).environment(\.opensDeck, deck)
        }
    }
}

extension GridModel {
    /// The next titles couldn't be had, and nobody has asked again yet.
    var stuck: Bool { failure != nil && !loading }
}

/// A page that is one grid under its name. A row's name can be a sentence, so it stands in the bar, or, headed,
/// large at the top where it can take two lines.
struct GridScroll<Content: View>: View {
    let title: String
    var note = ""
    var large = false
    var headed = false
    @ViewBuilder let content: () -> Content
    @Environment(AppModel.self) private var app
    /// The name at the top is scrolled away: the bar says it.
    @State private var past = false

    var body: some View {
        if headed {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: title).font(.largeTitle.bold()).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                        if !note.isEmpty { Text(verbatim: note).font(.subheadline).foregroundStyle(Theme.inkMuted) }
                    }
                    .padding(.horizontal, Theme.inset)
                    content()
                }
                .padding(.top, 4).padding(.bottom, 40)
            }
            .modifier(FollowsCards())
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 50 } action: { _, now in withAnimation(Motion.quick) { past = now } }
            .background(alignment: .top) { SearchGlow(colour: app.active?.color).ignoresSafeArea() }
            .background(Theme.canvas).navigationTitle(title).navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .principal) { Text(verbatim: title).font(.headline).lineLimit(1).opacity(past ? 1 : 0).accessibilityHidden(!past) } }
        } else {
            ScrollView { content().padding(.top, 8).padding(.bottom, 40) }
                .modifier(FollowsCards())
                .background(Theme.canvas).navigationTitle(title).navigationBarTitleDisplayMode(large ? .large : .inline).navigationSubtitle(note)
        }
    }
}

/// A row in full. Its titles are the row's own, so what it has loaded is there at once.
private struct RowPage: View {
    /// The one it was opened with, also where the place's rows are asked for anew meanwhile.
    @State private var feed: FeedModel
    let key: String
    let title: String
    @State private var end: RowEnd

    init(feed: FeedModel, key: String, title: String) {
        _feed = State(initialValue: feed); self.key = key; self.title = title
        _end = State(initialValue: RowEnd { await feed.next(key) })
    }

    var body: some View {
        let row = feed.rows.first { $0.key == key }
        GridScroll(title: row?.called(title) ?? title, note: row?.kicker ?? "", headed: true) {
            if row == nil, feed.state != .loading { Nothing(symbol: "film.stack", title: tr("Nothing here yet.")).frame(minHeight: 420) }
            else {
                HeadedWall(id: "grid", items: row?.items ?? [], latest: { [feed, key] in feed.rows.first { $0.key == key }?.items ?? [] }, going: row?.hasMore ?? true, stuck: end.stuck) { end.more() }
                    .animation(Motion.quick, value: end.stuck)
            }
        }
        .onAppear {
            feed.shows(true)
            end.more()
        }
        .onDisappear {
            feed.shows(false)
            end.stop()
        }
    }
}

/// The end of a row in full: whether what comes next couldn't be had.
@MainActor
@Observable
final class RowEnd {
    private(set) var stuck = false
    /// Asks for the row's next page and waits for it (`FeedModel.next`).
    @ObservationIgnored private let next: () async -> RowsLoader.More
    @ObservationIgnored private var running: Task<Void, Never>?

    init(_ next: @escaping () async -> RowsLoader.More) { self.next = next }

    /// Asked again meanwhile, it is the same asking.
    @discardableResult
    func more() -> Task<Void, Never> {
        if let running { return running }
        stuck = false
        let task = Task {
            var answer = RowsLoader.More.came(0)
            // A page can hold nothing new; the reader waits for one that does.
            while answer == .came(0), !Task.isCancelled { answer = await next() }
            guard !Task.isCancelled else { return }
            running = nil
            stuck = answer == .failed
        }
        running = task
        return task
    }

    /// The page is left.
    func stop() { running?.cancel(); running = nil }
}

/// One of Home's rows: the list it is cut from where that is known, else what the row has.
private struct HomeRowPage: View {
    let key: String
    let title: String
    @Environment(AppModel.self) private var app

    var body: some View {
        GridScroll(title: title, headed: true) {
            if let grid = app.extras.homeMore.grid(key) { GridView(id: "grid", grid: grid, featured: true) } else {
                let items = rowItems
                if items.isEmpty { Nothing(symbol: "film.stack", title: tr("Nothing here yet.")).frame(minHeight: 420) }
                else { HeadedWall(id: "grid", items: items, latest: { rowItems }) }
            }
        }
    }

    private var rowItems: [TitleRef] { ((app.home.rows.first { $0.id == key } ?? app.allRows.first { $0.id == key })?.items ?? []).filter { !$0.held(by: app.heldTitles) } }
}

/// Continue Watching or the new episodes in full: the first as a card as wide as the page, the rest as lines.
private struct OwnListPage<Cards: View>: View {
    let title: String
    let empty: Bool
    @ViewBuilder let cards: (CGFloat) -> Cards
    @Environment(\.pageWidth) private var page

    var body: some View {
        GridScroll(title: title, headed: true) {
            if empty { Nothing(symbol: "play.circle", title: tr("Nothing here yet."), text: tr("Nothing in progress yet. Press Play on something.")).frame(minHeight: 420) }
            else { LazyVStack(spacing: Theme.gap) { cards(page - Theme.inset * 2) }.padding(.horizontal, Theme.inset) }
        }
        .holdsStill(all: true).animation(Motion.open, value: empty)
    }
}

/// One thing left part-way, on a line.
private struct ContinueLine: View {
    let item: ContinueItem
    @Environment(AppModel.self) private var app

    var body: some View {
        let may = app.mayPlay(item), own = app.continuePicture(item), part = item.progress > 0 && item.upNext != true && item.airs == nil ? item.progress : nil
        Button { if may { app.resume(item) } else { app.openContinued(item) } } label: {
            TimelineView(.everyMinute) { t in
                PlayLine(art: own ?? Portraits.shared.wide(item.title, app.browse), or: item.title.backdrop, name: item.title.name, words: item.line(episode: nil, now: t.date),
                         progress: part, symbol: item.airs == nil ? "play.fill" : "clock")
            }
        }
        .buttonStyle(.sinks).contextMenu { ContinueDeeds(item: item) }
        .accessibilityElement(children: .ignore).accessibilityLabel(item.title.name).accessibilityValue(item.line(episode: nil, now: .now)).accessibilityAddTraits(.isButton)
        .seeksArt(of: own == nil ? item.title : nil)
    }
}

/// One new episode on a line.
private struct EpisodeLine: View {
    let episode: NewEpisode
    @Environment(AppModel.self) private var app

    var body: some View {
        let still = episodeStill(episode.still, sharp: true)
        let words = tr("S{s} E{e}", ["s": episode.season, "e": episode.episode]) + (episode.title.isEmpty ? "" : " · \(episode.title)")
        Button { app.play(episode) } label: {
            PlayLine(art: still ?? Portraits.shared.wide(episode.show, app.browse), or: episode.show.backdrop, name: episode.show.name, words: words)
        }
        .buttonStyle(.sinks).contextMenu { NewEpisodeDeeds(episode: episode) }
        .accessibilityElement(children: .ignore).accessibilityLabel(episode.show.name).accessibilityValue(words).accessibilityAddTraits(.isButton)
        .seeksArt(of: still == nil ? episode.show : nil)
    }
}

/// A picture with how far it is, the name, what is left, and play.
private struct PlayLine: View {
    let art: String?
    let or: String?
    let name: String
    let words: String
    var progress: Double?
    var symbol = "play.fill"
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        HStack(spacing: 12) {
            if !size.isAccessibilitySize {
                Art(url: art, or: or, side: 104).frame(width: 104, height: 60)
                    .overlay(alignment: .bottom) {
                        if let progress {
                            Capsule().fill(.white.opacity(0.35)).frame(height: 3)
                                .overlay(alignment: .leading) { GeometryReader { g in Capsule().fill(.white).frame(width: g.size.width * min(max(progress, 0), 1)) } }
                                .padding(6)
                        }
                    }
                    .clipShape(.rect(cornerRadius: 10))
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(verbatim: name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                Text(verbatim: words).font(.caption).foregroundStyle(Theme.inkMuted).lineLimit(2)
            }
            .multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: symbol).font(.footnote.bold()).foregroundStyle(Theme.ink).frame(width: 34, height: 34).background(Theme.elevated, in: .circle)
        }
        .padding(8).background(Theme.surface, in: .rect(cornerRadius: Theme.card)).contentShape(.rect)
    }
}

/// An addon's catalogue, all of it or a genre of it.
private struct CataloguePage: View {
    let catalogue: AddonCatalogue
    @State private var genre: String?
    @State private var asks = false
    @Environment(AppModel.self) private var app

    init(catalogue: AddonCatalogue, genre: String?) { self.catalogue = catalogue; _genre = State(initialValue: genre) }

    var body: some View {
        GridScroll(title: catalogue.name, note: genre.map(GenreNames.shown) ?? catalogue.addon, headed: true) { GridView(id: "grid", grid: app.extras.catalogues.grid(catalogue, genre: genre), featured: true).id(genre) }
            .toolbar { if !catalogue.genres.isEmpty { ToolbarItem(placement: .topBarTrailing) { FilterButton(on: genre != nil) { asks = true } } } }
            .sheet(isPresented: $asks) {
                FilterSheet(parts: [FilterPart(title: tr("Genre"), none: tr("Any genre"), choices: catalogue.genres.map { .init(value: $0, words: GenreNames.shown($0)) }, chosen: $genre)],
                            clear: genre == nil ? nil : { genre = nil })
            }
            .animation(Motion.quick, value: genre)
    }
}

/// Everything of a genre, a language, a studio: what stands out in it, in rows, or narrowed to one grid.
struct FilterPage: View {
    let session: BrowseSession
    /// Films or shows a PIN holds aren't here, nor is there a switch to them.
    let held: Set<Place>
    let filter: TitleFilter
    private let kinds: [String]
    @State private var kind: String
    @State private var feeds: [String: FeedModel] = [:]
    @State private var state = FilterState()
    @State private var asks = false
    @State private var narrowed: Narrowed?
    /// Scrolled into: the picture makes way for the rows.
    @State private var into = false
    @Environment(AppModel.self) private var app

    init(session: BrowseSession, held: Set<Place>, filter: TitleFilter, kind: String) {
        self.session = session; self.held = held; self.filter = filter
        kinds = held.leaves(filter.kinds)
        _kind = State(initialValue: kinds.contains(kind) ? kind : kinds.first ?? kind)
    }

    /// Shows have genres of their own, by other numbers.
    private var asked: TitleFilter {
        guard case .genre(_, let name) = filter else { return filter }
        return (kind == "movie" ? Genres.movieId(name) : Genres.tvId(name)).map { .genre(id: $0, name: name) } ?? filter
    }

    private var offer: FilterOffer {
        var o = FilterOffer(genres: FilterOffer.genres([kind]), years: true, services: session.browsing.services)
        if case .genre = filter { o.genres = [] }
        if case .year = filter { o.years = false }
        return o
    }

    private var name: String {
        switch filter {
        case .genre(_, let n): GenreNames.shown(n)
        case .year(let y): String(y)
        case .runtime(let m): tr("{n} min", ["n": m])
        case .studio(_, let n), .network(_, let n): n
        case .country(let iso, let n): TileList.countryName(iso, n)
        case .language(let iso, let n): Locale(identifier: Words.current.language).localizedString(forLanguageCode: iso).map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? n
        }
    }

    var body: some View {
        let around = session.around(asked, kind), feed = feeds[kind]
        let head = held.contains(.anime) ? (asked.hasFacts ? feed.flatMap { Self.pictured($0.rows, held) } : nil) : kinds.isEmpty ? nil : around.head.flatMap { h in h.pictured.map { TitleRef(id: "tmdb:\(kind):\($0)", type: kind == "movie" ? "movie" : "series", name: name, background: h.backdrop) } }
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                Text(ListWords.line(asked, kind: kind, name: name)).font(.subheadline).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.inset)
                if kinds.count > 1 {
                    Picker(tr("Type"), selection: $kind) { ForEach(kinds, id: \.self) { Text(FilterState.kind($0)).tag($0) } }.pickerStyle(.segmented).padding(.horizontal, Theme.inset)
                }
                if kinds.isEmpty { Nothing(symbol: "film.stack", title: tr("Nothing here yet.")).frame(minHeight: 380) }
                else if let narrowed, narrowed.grid != nil || narrowed.waits { GridView(id: "grid", grid: narrowed.waits ? nil : narrowed.grid, featured: true) } else if let feed { rows(feed).id(kind) }
            }
            .padding(.top, 4).padding(.bottom, 40)
        }
        .modifier(FollowsCards())
        .background(alignment: .top) {
            if let head, let art = Portraits.shared.wide(head, session) { Banner(url: art, or: head.backdrop, height: 420, stretches: false) { EmptyView() }.mask { LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom) }.opacity(into ? 0 : 0.45).ignoresSafeArea(edges: .top).transition(.opacity) }
        }
        .seeksArt(of: head)
        .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 90 } action: { _, now in withAnimation(Motion.quick) { into = now } }
        .background(Theme.canvas).navigationTitle(name).navigationBarTitleDisplayMode(.large)
        .modifier(OffersFilter(state: $state, offer: session.hasKey && !kinds.isEmpty ? offer : nil, open: $asks))
        .onChange(of: kind, initial: true) {
            guard !kinds.isEmpty else { return }
            around.start(app)
            if feeds[kind] == nil { feeds[kind] = FeedModel(session.browsing(held).titles(by: asked, kind: kind)) }
            feeds[kind]?.start()
            if state.genre.map({ !offer.genres.contains($0) }) == true { state.genre = nil }
            let filter = asked, browsing = session.browsing(held), kind = kind
            let next = Narrowed { GridModel(browsing.grid($0.wish([kind]), of: filter)) }
            next.follow(state)
            narrowed = next
        }
        .onChange(of: state) { narrowed?.follow(state) }
    }

    /// The head picture's title with Anime held: whether the usual one is an anime isn't said, and none in the rows is.
    static func pictured(_ rows: [FeedModel.Row], _ held: Set<Place>) -> TitleRef? {
        for r in rows { if let t = r.shown.first(where: { $0.backdrop != nil && !$0.held(by: held) }) { return t } }
        return nil
    }

    @ViewBuilder private func rows(_ feed: FeedModel) -> some View {
        switch feed.state {
        case .loading: ForEach(0..<3, id: \.self) { _ in ShelfWaiting(title: nil) }
        case .failed(let why): Failed(why: why, retry: feed.retry).frame(minHeight: 380)
        case .empty: Nothing(symbol: "film.stack", title: tr("Nothing here yet.")).frame(minHeight: 380)
        case .ready:
            LazyVStack(alignment: .leading, spacing: Theme.rows) {
                // A film's genre has rows of shows too, and the other way round.
                ForEach(feed.rows.filter { r in r.shown.contains { !$0.held(by: held) } }) { r in TitleShelf(id: r.key, title: r.called(r.title), items: r.shown.filter { !$0.held(by: held) }, ranked: r.isTen, goesOn: r.isTen ? nil : { feed.more(r.key) }) }
            }
        }
    }
}

/// A filter where there is something to filter with: without a TMDB key there isn't.
struct OffersFilter: ViewModifier {
    @Binding var state: FilterState
    let offer: FilterOffer?
    @Binding var open: Bool
    func body(content: Content) -> some View { if let offer { content.filters($state, offer, $open) } else { content } }
}
