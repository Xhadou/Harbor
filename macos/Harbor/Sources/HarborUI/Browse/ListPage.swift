import HarborKit
import Observation
import SwiftUI

/// All of one thing: a genre, a country, a studio, or a row of another page in full.
public enum ListPage: Hashable, Sendable {
    /// `kind` is "movie" or "tv".
    case filter(TitleFilter, kind: String)
    case row(Place, key: String, title: String)
    case catalogue(AddonCatalogue, genre: String?)
    /// One of Home's own rows.
    case home(String, title: String)

    static func brand(_ b: Brand) -> ListPage { .filter(b.kind == "tv" ? .network(id: b.number, name: b.name) : .studio(id: b.number, name: b.name), kind: b.kind) }
}

/// A grid's titles as they come, page after page.
@MainActor
@Observable
final class GridModel {
    private(set) var items: [TitleRef] = []
    private(set) var loading = false
    private(set) var done = false
    private(set) var failure: BrowseFailure?
    @ObservationIgnored private let grid: TitleGrid
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ grid: TitleGrid) { self.grid = grid }

    /// `more`, back when it is there.
    func next() async {
        more()
        while let task { await task.value }
    }

    func more() {
        guard task == nil, !done else { return }
        loading = true
        task = Task { [weak self, grid] in
            let shown = await grid.more()
            guard let self else { return }
            let had = items.count
            if shown.items.count > had { items += shown.items.dropFirst(had).map(TitleRef.init) }
            done = shown.done
            failure = shown.failure
            loading = false
            task = nil
            // A page can hold nothing new; the reader waits for one that does.
            if !shown.done, shown.failure == nil, items.count == had { more() }
        }
    }
}

struct ListScreen: View {
    let model: AppModel
    let session: BrowseSession
    let list: ListPage
    let active: Bool

    var body: some View {
        switch list {
        case .filter(let filter, let kind): FilterScreen(model: model, session: session, filter: filter, kind: kind, active: active)
        case .row(let place, let key, let title): RowScreen(model: model, session: session, feed: session.feed(place), key: key, title: title, active: active)
        case .home(let key, let title): HomeRowScreen(model: model, session: session, key: key, title: title, active: active)
        case .catalogue(let c, let genre): CatalogueScreen(model: model, session: session, catalogue: c, genre: genre, active: active)
        }
    }
}

/// The scroll view, keys, back button and fading top every page laid over a place has.
struct UnderPage<Content: View>: View {
    let model: AppModel
    let nav: CardNav
    let active: Bool
    var focused: FocusState<Bool>.Binding
    var toTop = false
    var lines: () -> [CardNav.Line]
    @ViewBuilder let content: (CardSizes) -> Content
    @State private var viewport: CGSize = .zero
    @State private var scrolled = false
    @Environment(\.windowWidth) private var windowWidth

    var body: some View {
        // Each time, as a page may hand over what it shows now rather than where to look it up.
        let _ = (nav.lines = lines)
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    Color.clear.frame(height: 0).id("top")
                    if viewport.width > 0 { content(CardSizes(width: viewport.width, windowWidth: windowWidth)) }
                }
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.bottom, 72)
                .background(alignment: .top) { KeyScroller(nav: nav, proxy: proxy) }
            }
            .scrollIndicators(.automatic)
            .topButton(toTop)
            .quiets(nav)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y > 24 } action: { _, past in withAnimation(Motion.quick) { scrolled = past } }
        }
        .background(Theme.canvas)
        .overlay(alignment: .top) { TopFade().opacity(scrolled ? 1 : 0) }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { viewport = $0 }
        .cardKeys(nav, focused: focused, when: active, model: model, escape: model.back)
    }
}

/// Words fade out under the top of a page before they reach the back button.
struct TopFade: View {
    var body: some View {
        LinearGradient(stops: [.init(color: Theme.canvas, location: 0), .init(color: Theme.canvas.opacity(0.94), location: 0.62), .init(color: Theme.canvas.opacity(0), location: 1)],
                       startPoint: .top, endPoint: .bottom)
            .frame(height: 92)
            .underSidebar()
            .allowsHitTesting(false)
    }
}

/// A row in full ("See all"). Its titles are the row's own, so what it has loaded is there at once.
private struct RowScreen: View {
    let model: AppModel
    let session: BrowseSession
    let feed: FeedModel
    let key: String
    let title: String
    let active: Bool
    @State private var nav = CardNav()
    @FocusState private var focused: Bool

    private var row: FeedModel.Row? { feed.rows.first { $0.key == key } }

    var body: some View {
        UnderPage(model: model, nav: nav, active: active, focused: $focused,
                  lines: { [feed, key] in [.init(row: "grid", items: feed.rows.first { $0.key == key }?.items.map(\.id) ?? [], columns: columns)] }) { sizes in
            let _ = remember(sizes.columns)
            PageHeading(title: title, note: row?.kicker, under: true).padding(.bottom, 28)
            TitleGridView(model: model, session: session, nav: nav, row: "grid", items: row?.items ?? [], sizes: sizes, loading: row?.hasMore == true, more: { feed.more(key) })
        }
        .onAppear { nav.onDwell = { id in if let t = row?.items.first(where: { $0.id == id.item }) { session.rested(on: t) } } }
    }

    private var columns: Int { shape.columns }
    @State private var shape = GridShape()
    private func remember(_ n: Int) { shape.columns = n }
}

/// How many cards the grid has side by side, for the arrow keys. Not observed: nothing is drawn from it.
final class GridShape {
    var columns = 1
    /// Names beside each other in a page's list.
    var lists = 1
}

/// Everything of a genre, a language, a studio (filter.tsx): what stands out in it, in rows, or all
/// of it in one grid that can be sorted and narrowed.
private struct FilterScreen: View {
    let model: AppModel
    let session: BrowseSession
    let filter: TitleFilter
    let active: Bool
    @State private var kind: String
    @State private var showsAll = false
    @State private var sort = TitleSort.popular
    @State private var genre: Int?
    @State private var decade: Int?
    @State private var feeds: [String: FeedModel] = [:]
    @State private var grid: GridModel?
    @State private var gridKey = ""
    /// A network's films: those of the company of its name.
    @State private var films: TitleFilter?
    /// Whom a genre's rows are about, once TMDB has said.
    @State private var faces: [String: PersonRef] = [:]
    @State private var text = ""
    @FocusState private var searching: Bool
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @FocusState private var focused: Bool

    init(model: AppModel, session: BrowseSession, filter: TitleFilter, kind: String, active: Bool) {
        self.model = model; self.session = session; self.filter = filter; self.active = active
        _kind = State(initialValue: kind)
    }

    /// Shows have genres of their own, by other numbers.
    private var asked: TitleFilter {
        if case .network = filter, kind == "movie", let films { return films }
        guard case .genre(_, let name) = filter else { return filter }
        return (kind == "movie" ? Genres.movieId(name) : Genres.tvId(name)).map { .genre(id: $0, name: name) } ?? filter
    }

    private var kinds: [String] {
        switch filter {
        case .genre(_, let name): [Genres.movieId(name) != nil ? "movie" : nil, Genres.tvId(name) != nil ? "tv" : nil].compactMap { $0 }
        case .runtime: ["movie"]
        case .network: films == nil ? ["tv"] : ["movie", "tv"]
        case .studio, .year, .country, .language: ["movie", "tv"]
        }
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

    private var feed: FeedModel? { feeds[kind] }

    var body: some View {
        // Read here: set as the page appears, a change would go unseen if only the page's inside read them.
        let feed = feed, grid = grid
        UnderPage(model: model, nav: nav, active: active && !searching, focused: $focused, lines: lines) { sizes in
            let _ = (shape.columns = sizes.columns)
            heading
            controls.padding(.top, isBrand ? 8 : 22).padding(.bottom, 30)
            if showsAll {
                everything(grid, sizes).transition(.opacity)
            } else {
                rows(feed, sizes).id(kind).transition(.opacity)
            }
        }
        .onAppear { open(); nav.onDwell = dwell }
        .onChange(of: kind) { genre = nil; open() }
        .task { await findFilms() }
        .task(id: feed?.rows.count) { await meet() }
        .onChange(of: [text, "\(grid?.items.count ?? 0)", gridKey]) { readOn() }
        .animation(Motion.quick, value: films)
        .onChange(of: [sort.rawValue, "\(genre ?? 0)", "\(decade ?? 0)", "\(showsAll)", kind]) { if showsAll { makeGrid() } }
    }

    @ViewBuilder private var heading: some View {
        let line = ListWords.line(asked, kind: kind, name: name)
        if isBrand {
            ArtHead(art: around.head?.backdrop, kicker: ListWords.kicker(filter), logo: around.head?.logo, title: name, note: ListWords.facts(around.head), text: line) { EmptyView() }
        } else if case .genre(_, let own) = filter, !session.isKid {
            GenreHeading(name: own, note: line) { other in
                let as_ = kind == "tv" && Genres.tvId(other) == nil ? "movie" : kind
                guard let id = as_ == "movie" ? Genres.movieId(other) : Genres.tvId(other) else { return }
                model.open(.list(.filter(.genre(id: id, name: other), kind: as_)), from: nil)
            }
        } else {
            PageHeading(title: name, note: line, under: true)
        }
    }

    /// A studio, a network or a country, which has a look of its own.
    private var isBrand: Bool { filter.hasFacts && session.hasKey && !session.isKid }

    private func findFilms() async {
        guard case .network(_, let name) = filter, films == nil else { return }
        films = await session.browsing.films(of: name)
    }

    /// The people a genre's rows are about, one after the other.
    private func meet() async {
        guard case .genre(_, let genre) = filter else { return }
        for r in feed?.rows ?? [] {
            guard faces[r.key] == nil, let p = GenrePerson.inRow(r.key, of: genre), let hit = try? await session.browsing.person(for: p) else { continue }
            withAnimation(Motion.quick) { faces[r.key] = PersonRef(number: hit.id, name: hit.name, photo: hit.photo) }
        }
    }

    private var blank: Bool { text.nilIfBlank == nil }
    private var found: [TitleRef] { BrandSearch.narrowed(grid?.items ?? [], text) { $0.name } }

    /// TMDB can't look for a name within a studio, so more of its list is read until enough of it fits.
    private func readOn() {
        guard showsAll, let grid, !grid.done, grid.failure == nil, BrandSearch.goesOn(text, found: found.count, read: grid.items.count) else { return }
        grid.more()
    }

    private var around: AroundModel { session.around(asked, kind) }

    private func open() {
        around.start(model)
        if feeds[kind] == nil { feeds[kind] = FeedModel(session.browsing.titles(by: asked, kind: kind)) }
        feeds[kind]?.start()
    }

    private func makeGrid() {
        let key = "\(kind)|\(sort)|\(genre ?? 0)|\(decade ?? 0)"
        guard key != gridKey else { return }
        gridKey = key
        let next = GridModel(session.browsing.grid(by: asked, kind: kind, sort: sort, genre: genre, decade: decade))
        next.more()
        withAnimation(Motion.quick) { grid = next }
    }

    private func dwell(_ id: CardID) {
        let t = id.row == "grid" ? grid?.items.first { $0.id == id.item } : feed?.rows.first { $0.key == id.row }?.items.first { $0.id == id.item } ?? around.title(id)
        if let t { session.rested(on: t) }
    }

    private func lines() -> [CardNav.Line] {
        showsAll ? [.init(row: "grid", items: found.map(\.id), columns: shape.columns)]
            : around.above + (feed?.rows ?? []).map { r in .init(row: r.key, items: (about(r).map { [$0.card.id] } ?? []) + r.items.map(\.id)) } + around.below
    }

    private var controls: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { pickers; Spacer(minLength: 0); narrowing }
            VStack(alignment: .leading, spacing: 12) { HStack(spacing: 12) { pickers }; narrowing }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, Theme.pageInset)
        .animation(Motion.quick, value: showsAll)
    }

    @ViewBuilder private var pickers: some View {
        if kinds.count > 1 { PillPicker(kinds.map { ($0, $0 == "movie" ? tr("Movies") : tr("Shows")) }, value: $kind) }
        PillPicker([(false, tr("Highlights")), (true, tr("Everything"))], value: $showsAll)
    }

    @ViewBuilder private var narrowing: some View {
        if showsAll {
            HStack(spacing: 8) {
                if isBrand { PageSearchField(prompt: name.count > 14 ? tr("Search") : tr("Search {name}", ["name": name]), text: $text, focus: $searching).frame(width: 190) }
                if !isGenre {
                    ChoiceMenu(title: tr("Genre"), none: tr("Any genre"), options: (kind == "movie" ? Genres.movie : Genres.tv).map { ($0.id, GenreNames.shown($0.name)) }, value: $genre)
                }
                if !isYear { ChoiceMenu(title: tr("Decade"), none: tr("Any year"), options: decades, value: $decade) }
                SortMenu(options: TitleSort.allCases.map { ($0, SortNames.shown($0.label)) }, value: $sort)
            }
            .disabled(!session.hasKey)
            .opacity(session.hasKey ? 1 : 0)
            .transition(.opacity)
        }
    }

    private var isGenre: Bool { if case .genre = filter { true } else { false } }
    private var isYear: Bool { if case .year = filter { true } else { false } }
    private var decades: [(Int, String)] {
        let now = session.browsing.clock.wall().year / 10 * 10
        return stride(from: now, through: 1950, by: -10).map { ($0, "\($0)–\($0 + 9)") }
    }

    @ViewBuilder private func rows(_ feed: FeedModel?, _ sizes: CardSizes) -> some View {
        if let feed {
            switch feed.state {
            case .loading:
                VStack(alignment: .leading, spacing: 44) { ForEach(0..<3, id: \.self) { _ in RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5) } }
            case .failed(let why): FailureNote(why: why, model: model, retry: feed.retry)
            case .empty: PageNote(symbol: "film.stack", title: tr("Nothing here yet."), text: tr("Nothing matches. Try something else."))
            case .ready:
                VStack(alignment: .leading, spacing: 44) {
                    AroundTop(model: model, session: session, around: around, nav: nav, sizes: sizes)
                    ForEach(Array(feed.rows.enumerated()), id: \.element.id) { i, r in
                        TitleRow(model: model, session: session, nav: nav, row: r.key, title: r.title, kicker: r.kicker, items: r.items, sizes: sizes, first: i < 2, about: about(r), all: person(r.key), more: { feed.more(r.key) })
                    }
                    AroundRest(model: model, session: session, around: around, nav: nav, sizes: sizes, name: name)
                }
            }
        }
    }

    private func about(_ r: FeedModel.Row) -> RowPerson? {
        guard case .genre(_, let genre) = filter, let p = GenrePerson.inRow(r.key, of: genre), let go = person(r.key) else { return nil }
        let met = faces[r.key]
        return RowPerson(person: PersonRef(number: met?.number ?? 0, name: p.name, photo: met?.photo?.replacing("/w342/", with: "/h632/").replacing("/w185/", with: "/h632/")), what: Words.current.text(p.what)) { rect in
            if let met { model.open(.person(met), from: rect.map { PageOrigin(rect: $0, art: met.photo) }) } else { go() }
        }
    }

    /// The heading of a row about someone leads to their page.
    private func person(_ key: String) -> (() -> Void)? {
        guard case .genre(_, let genre) = filter, let p = GenrePerson.inRow(key, of: genre) else { return nil }
        return {
            Task {
                guard let hit = try? await session.browsing.person(for: p) else { return }
                model.open(.person(PersonRef(number: hit.id, name: hit.name, photo: hit.photo)), from: nil)
            }
        }
    }

    @ViewBuilder private func everything(_ grid: GridModel?, _ sizes: CardSizes) -> some View {
        if let grid {
            if let why = grid.failure, grid.items.isEmpty {
                FailureNote(why: why, model: model, retry: grid.more)
            } else if found.isEmpty, grid.done || !blank && !BrandSearch.goesOn(text, found: 0, read: grid.items.count) {
                PageNote(symbol: "film.stack", title: tr("Nothing here yet."), text: blank ? tr("Nothing matches. Try something else.") : tr("Nothing matches those filters yet."))
            } else {
                TitleGridView(model: model, session: session, nav: nav, row: "grid", items: found, sizes: sizes, loading: !grid.done && (blank || BrandSearch.goesOn(text, found: found.count, read: grid.items.count)), more: grid.more)
                    .id(gridKey)
                    .transition(.opacity)
            }
        }
    }
}

/// Any of a list, or none: the picked one's name takes the place of the menu's.
struct ChoiceMenu<Value: Hashable>: View {
    let title: String
    let none: String
    let options: [(Value, String)]
    @Binding var value: Value?

    var body: some View {
        PanelMenu {
            PanelChoice(none, on: value == nil) { value = nil }
            PanelRule()
            ForEach(options, id: \.0) { o in PanelChoice(o.1, on: value == o.0) { value = o.0 } }
        } label: { MenuPill(text: options.first { $0.0 == value }?.1 ?? title, on: value != nil) }
            .buttonStyle(.plain)
            .fixedSize()
    }
}

struct SortMenu<Value: Hashable>: View {
    let options: [(Value, String)]
    @Binding var value: Value
    var symbol: String? = "arrow.up.arrow.down"

    var body: some View {
        PanelMenu {
            ForEach(options, id: \.0) { o in PanelChoice(o.1, on: value == o.0) { value = o.0 } }
        } label: { MenuPill(text: options.first { $0.0 == value }?.1 ?? "", symbol: symbol) }
            .buttonStyle(.plain)
            .fixedSize()
            .accessibilityLabel(symbol == nil ? tr("Source") : tr("Sort"))
    }
}

struct MenuPill: View {
    let text: String
    var symbol: String?
    var on = false
    @State private var over = false

    var body: some View {
        HStack(spacing: 6) {
            if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.inkMuted) }
            Text(text)
            Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(on ? .black.opacity(0.6) : Theme.inkSubtle)
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(on ? Color.black : Theme.ink)
        .padding(.horizontal, 14)
        .frame(height: 34)
        .background(on ? AnyShapeStyle(Theme.ink) : AnyShapeStyle(over ? Theme.fill : Theme.fillWell), in: .capsule)
        .contentShape(Capsule())
        .onHover { over = $0 }
        .animation(Motion.quick, value: over)
        .animation(Motion.quick, value: on)
    }
}

/// The names of the ways to sort, which HarborKit gives in English.
enum SortNames {
    static func shown(_ s: String) -> String { Words.current.text(s) }
    static let keys = [
        trKey("Popular"), trKey("Top rated"), trKey("Newest"), trKey("Oldest"), trKey("Recent"), trKey("A-Z"), trKey("Year"), trKey("Popularity"), trKey("Rating"),
    ]
}
