import HarborKit
import SwiftUI

/// What stands between Discover's rows of titles, by the names an arrangement knows them by.
enum DiscoverPart: Hashable, Identifiable {
    case row(String)
    /// A newspaper's best shows, the registry's newest films: lists that are rows.
    case nyt, registry
    case awards, lists, studios, networks, people

    var id: String {
        switch self {
        case .row(let k): k
        case .nyt: "special:nyt-tv"
        case .registry: "special:film-registry"
        case .awards: "special:awards"
        case .lists: "special:canon"
        case .studios: "special:studios"
        case .networks: "special:networks"
        case .people: "special:people"
        }
    }

    /// Rows by taste come first and between; each of the others after so many of them.
    static func order(_ rows: [String], has: Set<DiscoverPart>, _ look: PageRows) -> [DiscoverPart] {
        var out = rows.map(DiscoverPart.row)
        let places: [(Int, DiscoverPart)] = [(2, .awards), (3, .nyt), (4, .lists), (5, .people), (6, .studios), (7, .registry), (8, .networks)]
        for (n, (at, p)) in places.filter({ has.contains($0.1) }).enumerated() { out.insert(p, at: min(at, rows.count) + n) }
        guard look.changed else { return out }
        let by = Dictionary(out.map { ($0.id, $0) }) { a, _ in a }
        return FeedOrder.keys(out.map(\.id), look).compactMap { by[$0] }
    }
}

/// Where someone goes who doesn't know yet what to watch: the kinds of title, the services, rows by taste, and
/// what others chose.
struct DiscoverPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        Group {
            if let b = app.browse, !b.isKid { DiscoverRows(session: b, feed: b.feed(.discover)).id(ObjectIdentifier(b)) } else { WaitingPage() }
        }
        .navigationTitle(app.sidebar.all.first { $0.place == .discover }?.title ?? tr("nav.discover")).toolbarTitleDisplayMode(.inlineLarge)
    }
}

private struct DiscoverRows: View {
    let session: BrowseSession
    let given: FeedModel
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var page
    /// Made when the page was pulled down.
    @State private var anew: FeedModel?

    init(session: BrowseSession, feed: FeedModel) { self.session = session; given = feed }

    private var feed: FeedModel { anew ?? given }
    private var extras: DiscoverModel { session.extras }
    private var has: Set<DiscoverPart> {
        var out = Set<DiscoverPart>()
        guard feed.state != .loading else { return out }
        if !extras.awards.isEmpty { out.insert(.awards) }
        if !extras.shelf.isEmpty { out.insert(.lists) }
        if let first = extras.rows.first, !first.head.isEmpty { out.insert(.nyt) }
        if extras.rows.count > 1 { out.insert(.registry) }
        guard session.hasKey else { return out }
        if !extras.studios.isEmpty { out.insert(.studios) }
        if !extras.networks.isEmpty { out.insert(.networks) }
        if !session.ranks.front.isEmpty { out.insert(.people) }
        return out
    }

    var body: some View {
        let look = app.pageRows(.discover), rows = FeedOrder.there(feed.rows)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.rows) {
                PlaceTiles(session: session)
                ServicesShelf(services: session.browsing.services)
                if feed.state == .ready { RowGaps(feed: feed, height: 280) }
                ForEach(DiscoverPart.order(rows.map(\.key), has: has, look)) { p in part(p, rows, look.renamed[p.id]) }
                foot
            }
            .padding(.top, 8).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden).background(Theme.canvas)
        .pullsAnew(.discover, session) { anew = $0 }
        .animation(Motion.quick, value: feed.state)
        .task {
            feed.start()
            if session.hasKey { await session.ranks.loadFront() }
        }
        .onChange(of: FeedRows.Known(feed), initial: true) { session.cards.take(feed.rows) }
        .onChange(of: Reach.shared.on) { _, on in if on, feed.state != .ready || feed.missing > 0 { feed.retry() } }
    }

    @ViewBuilder private func part(_ p: DiscoverPart, _ rows: [FeedModel.Row], _ name: String?) -> some View {
        let small = CardSize.poster(page) * 1.32
        switch p {
        case .row(let key): if let r = rows.first(where: { $0.key == key }) { FeedShelf(row: r, name: name, place: .discover, feed: feed) }
        case .nyt: if let l = extras.rows.first { list(l, name) }
        case .registry: if let l = extras.rows.last { list(l, name) }
        case .awards:
            Shelf(name ?? tr("Browse by Award"), items: extras.awards) { a in AwardTile(award: a, awards: extras.history, width: small) }
        case .lists:
            Shelf(name ?? tr("The canon"), items: extras.shelf) { l in
                let from = "canon|\(l.id)", first = l.head.first.map { TitleRef(l.meta($0)) }
                Button { Way.shared.open(.curated(l.id), from: from) } label: { NameTile(name: l.shownTitle, note: Words.current.text(l.curator), art: first.flatMap { Portraits.shared.wide($0, session) }, or: first?.backdrop, width: small * 1.3, source: from) }.buttonStyle(.sinks).seeksArt(of: first)
            }
        case .studios: BrandShelf(title: name ?? tr("Top studios"), brands: extras.studios, kind: .studio)
        case .networks: BrandShelf(title: name ?? tr("Top networks"), brands: extras.networks, kind: .network)
        case .people:
            Shelf(name ?? tr("Top People"), items: session.ranks.front, more: { app.open(.people) }) { p in FaceTile(person: p, row: "people") }
        }
    }

    private func list(_ l: CuratedList, _ name: String?) -> some View {
        TitleShelf(id: "list-\(l.id)", title: name ?? l.shownTitle, note: Words.current.text(l.curator), items: l.head.map { TitleRef(l.meta($0)) }, more: { app.open(.curated(l.id)) })
    }

    @ViewBuilder private var foot: some View {
        switch feed.state {
        case .loading: ForEach(0..<3, id: \.self) { _ in ShelfWaiting(title: nil) }
        case .failed(let why): Failed(why: why, retry: feed.retry).frame(minHeight: 300)
        case .empty: EmptyView()
        case .ready where feed.missing > 0 && FeedOrder.gaps(feed.rows) == .each: MissingRows(retry: feed.retry)
        case .ready: EmptyView()
        }
        if feed.state != .loading, feed.state != .failed(.noKey), !session.hasKey {
            Nothing(symbol: "key", title: tr("Add a TMDB key for the full Loaf"), text: tr("It is free. Add one in Settings."), action: tr("Open Settings")) { Way.shared.settings = .init(page: "advanced") }
        }
        if app.places.contains(.catalogs) {
            Button { Way.shared.open(.catalogs) } label: {
                HStack {
                    Label { Text(app.sidebar.all.first { $0.place == .catalogs }?.title ?? tr("nav.catalogs")) } icon: { NavigationMark("catalogs", size: 22, fallback: "square.grid.2x2") }
                    Spacer()
                    Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Theme.inkSubtle)
                }
                .font(.headline).foregroundStyle(Theme.ink).padding(.horizontal, 18).frame(minHeight: 56).background(Theme.surface, in: .rect(cornerRadius: Theme.card)).contentShape(.rect)
            }
            .buttonStyle(.sinks).padding(.horizontal, Theme.inset)
        }
    }
}

/// Movies, Shows, Anime and the collections, two by two, each with a picture from inside.
private struct PlaceTiles: View {
    let session: BrowseSession
    @Environment(AppModel.self) private var app
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        let places = [Place.movies, .shows, .anime, .collections].filter(app.places.contains), names = app.sidebar.all, faces = faces(places)
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: Theme.gap), count: size.isAccessibilitySize ? 1 : 2), spacing: Theme.gap) {
            ForEach(places, id: \.self) { p in
                let from = "place|\(p.rawValue)", name = names.first { $0.place == p }?.title ?? p.title, face = faces[p], saga = p == .collections ? series : nil
                let art = saga.map { Portraits.shared.wide(Portraits.id($0), or: $0.backdrop, session) } ?? face.map { Portraits.shared.wide($0, session) }
                Button { Way.shared.open(p, from: from) } label: { NameTile(name: name, art: art ?? nil, or: face?.backdrop ?? saga?.backdrop, source: from, font: .title3.bold()) }.buttonStyle(.sinks)
                    .seeksArt(of: face)
            }
        }
        .padding(.horizontal, Theme.inset)
        .task { for p in places where p != .collections { session.feed(p).start() } }
        .task(id: series?.id) { if let series { await Portraits.shared.look(for: series, session) } }
    }

    /// The film series pictured on Collections; with Movies held there is none.
    private var series: Saga? { app.heldPlaces.contains(.movies) ? nil : session.sagas.front.first?.saga }

    /// Each place's best known title that no tile before it shows.
    private func faces(_ places: [Place]) -> [Place: TitleRef] {
        var taken = Set<String>(), out: [Place: TitleRef] = [:]
        for p in places where p != .collections {
            let f = session.feed(p)
            guard let t = (f.rows.first?.items ?? f.hero).first(where: { $0.background != nil && !taken.contains($0.name) }) ?? f.hero.first(where: { !taken.contains($0.name) }) else { continue }
            taken.insert(t.name)
            out[p] = t
        }
        return out
    }
}

/// The services the profile ticked.
struct ServicesShelf: View {
    let services: [StreamingService]
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var page

    var body: some View {
        if !services.isEmpty {
            let title = tr("Your Streaming")
            Shelf(title, items: services, more: { app.open(.list(.home(OwnList.services, title: title))) }) { ServiceTile(service: $0, width: CardSize.poster(page) * 1.24) }
        }
    }
}

struct ServiceTile: View {
    let service: StreamingService
    var width: CGFloat?
    @Environment(\.zoom) private var zoom

    var body: some View {
        let from = "service|\(service.key)"
        Button { Way.shared.open(.service(service), from: from) } label: {
            ServiceMark(service: service, width: 118)
                .padding(.horizontal, 10).frame(width: width).frame(maxWidth: width == nil ? .infinity : nil).frame(minHeight: 80)
                .background(LinearGradient(colors: [Color(css: service.tint).mix(with: .black, by: 0.62), Theme.surface], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: Theme.card))
                .clipShape(.rect(cornerRadius: Theme.card)).growsPage(from, zoom)
        }
        .buttonStyle(.sinks)
    }
}

/// A service's own mark in white; its name where there is none.
struct ServiceMark: View {
    let service: StreamingService
    /// How tall a word like Netflix' stands. Marks of another shape take the same room for the eye.
    var height: CGFloat = 25
    /// The widest it may be.
    let width: CGFloat
    var side = Alignment.center
    @ScaledMetric(relativeTo: .headline) private var scale = 1.0

    var body: some View {
        if let mark = BundledArt.image("services/\(service.logo)") {
            let size = Self.size(mark.size, height * min(scale, 1.5), within: width)
            Image(uiImage: mark).resizable().renderingMode(.template).foregroundStyle(Theme.ink).frame(width: size.width, height: size.height)
                .accessibilityElement().accessibilityLabel(service.name)
        } else {
            Text(verbatim: service.name).font(height > 30 ? .largeTitle.bold() : .headline).foregroundStyle(Theme.ink).multilineTextAlignment(side == .center ? .center : .leading)
                .lineLimit(service.name.contains(" ") ? 2 : 1).minimumScaleFactor(0.5).dynamicTypeSize(...DynamicTypeSize.accessibility2)
        }
    }

    /// As much area as a mark of Netflix' shape has at that height.
    static func size(_ mark: CGSize, _ height: CGFloat, within width: CGFloat) -> CGSize {
        let shape = mark.width / max(mark.height, 1), w = min(height * (3.7 * shape).squareRoot(), width)
        return CGSize(width: w, height: w / shape)
    }
}

/// All of them on one page.
struct ServicesPage: View {
    let title: String
    let services: [StreamingService]

    var body: some View {
        GridScroll(title: title, large: true) {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: Theme.gap), GridItem(.flexible(), spacing: Theme.gap)], spacing: Theme.gap) { ForEach(services) { ServiceTile(service: $0) } }.padding(.horizontal, Theme.inset)
        }
    }
}

/// A prize, over a film that won it.
private struct AwardTile: View {
    let award: Award
    let awards: Awards
    let width: CGFloat
    @Environment(AppModel.self) private var app
    @State private var film: TitleRef?
    /// What was held when it was chosen.
    @State private var held: Set<Place>?

    var body: some View {
        let from = "award|\(award.id)"
        Button { Way.shared.open(.award(award), from: from) } label: { NameTile(name: Words.current.text(award.name), art: film.flatMap { Portraits.shared.wide($0, app.browse) }, or: film?.backdrop, width: width, source: from) }
            .buttonStyle(.sinks).seeksArt(of: film)
            .task(id: app.heldTitles) {
                let now = app.heldTitles
                guard film == nil || held != now, let b = app.browse else { return }
                film = nil
                let found = try? await HeldCheck(now, b.browsing).first(1, of: await awards.summary(award).films.map(TitleRef.init)).first
                if !Task.isCancelled { film = found; held = now }
            }
    }
}

/// Studios or networks by their marks, on dark tiles.
private struct BrandShelf: View {
    let title: String
    let brands: [Brand]
    let kind: Brand.Kind
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var page

    var body: some View {
        Shelf(title, items: brands, more: { app.open(.brands(kind)) }) { BrandTile(brand: $0, width: CardSize.poster(page) * 1.24, row: "brands") }
    }
}

struct BrandTile: View {
    let brand: Brand
    var width: CGFloat?
    let row: String
    @Environment(\.zoom) private var zoom

    var body: some View {
        let from = "\(row)|\(brand.id)"
        Button { Way.shared.open(.list(.brand(brand)), from: from) } label: {
            TitleMark(TitleRef(id: brand.id, type: "brand", name: brand.name, logo: brand.logo), width: 104, height: 40, font: .subheadline.weight(.semibold), side: .center).dynamicTypeSize(...DynamicTypeSize.accessibility2)
                .padding(.horizontal, 12).frame(width: width).frame(maxWidth: width == nil ? .infinity : nil).frame(minHeight: 84)
                .background(Theme.elevated, in: .rect(cornerRadius: Theme.card)).clipShape(.rect(cornerRadius: Theme.card)).growsPage(from, zoom)
        }
        .buttonStyle(.sinks).accessibilityLabel(brand.name)
    }
}

/// Someone, round, with their name under it.
struct FaceTile: View {
    let person: PersonRef
    let row: String
    @Environment(\.zoom) private var zoom

    var body: some View {
        let from = "\(row)|\(person.id)"
        Button { Way.shared.open(.person(person), from: from) } label: {
            VStack(spacing: 8) {
                Art(url: person.photo, side: 144, keeps: .top, without: person.name.split(separator: " ").compactMap(\.first).prefix(2).map(String.init).joined())
                    .frame(width: 96, height: 96).clipShape(.circle).growsPage(from, zoom)
                VStack(spacing: 2) {
                    Text(verbatim: person.name).font(.caption.weight(.medium)).foregroundStyle(Theme.ink)
                    if let n = person.note { Text(verbatim: n).font(.caption2).foregroundStyle(Theme.inkMuted) }
                }
                .multilineTextAlignment(.center).lineLimit(2)
            }
            .frame(width: 104)
        }
        .buttonStyle(.sinks).accessibilityElement(children: .combine)
    }
}
