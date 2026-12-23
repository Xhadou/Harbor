import HarborKit
import Observation
import SwiftUI

/// A streaming service's own mark, drawn in one colour (service-logo.tsx); its name where the mark is missing.
struct ServiceMark: View {
    let service: StreamingService
    var height: CGFloat = 26
    var width: CGFloat = 150
    var side = Alignment.center

    var body: some View {
        if let i = BundledArt.image("services/\(service.logo)") {
            let tall = height * service.logoScale, aspect = i.size.width / max(i.size.height, 1), w = min(width, tall * aspect)
            Image(nsImage: i).resizable().renderingMode(.template).foregroundStyle(Theme.ink)
                .frame(width: w, height: w / aspect).frame(maxWidth: width, minHeight: height, alignment: side)
                .accessibilityLabel(service.name)
        } else {
            Text(verbatim: service.name).font(.system(size: height * 0.62, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
        }
    }
}

/// Home's way to the services the profile has ticked (streaming-rail.tsx).
struct ServicesRow: View {
    let model: AppModel
    let nav: CardNav
    let sizes: CardSizes
    static let row = "services"
    private static let height: CGFloat = 80

    @MainActor static func services(_ model: AppModel) -> [StreamingService] { model.setting("homeMode")?.string == "classic" ? [] : model.browse?.browsing.services ?? [] }
    @MainActor static func line(_ model: AppModel) -> CardNav.Line { .init(row: row, items: services(model).map(\.id)) }

    var body: some View {
        let list = Self.services(model)
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: tr("Your Streaming"))
                Strip(row: Self.row, items: list, nav: nav, cell: sizes.tile, height: Self.height) { s, rect in
                    model.open(.service(s), from: rect.map { PageOrigin(rect: $0, art: nil, aspect: Self.height / sizes.tile) })
                } card: { s, _, lit in
                    ServiceMark(service: s, width: sizes.tile - 44)
                        .frame(width: sizes.tile, height: Self.height)
                        .background(lit ? Theme.raised : Theme.elevated, in: .rect(cornerRadius: Theme.cardRadius))
                        .lift(lit, width: sizes.tile)
                        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
                }
            }
            .id(Self.row)
            .transition(.opacity)
        }
    }
}

/// One category of a service, page after page.
@MainActor
@Observable
private final class ServiceModel {
    private(set) var films: [TitleRef] = []
    private(set) var shows: [TitleRef] = []
    private(set) var together: [TitleRef] = []
    private(set) var loading = true
    private(set) var filmsDone = false
    private(set) var showsDone = false
    private(set) var failure: BrowseFailure?
    @ObservationIgnored private let titles: ServiceTitles
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ titles: ServiceTitles) { self.titles = titles }

    var done: Bool { filmsDone && showsDone }

    func more(films askFilms: Bool = true, shows askShows: Bool = true) {
        guard task == nil, askFilms && !filmsDone || askShows && !showsDone else { return }
        task = Task { [weak self, titles] in
            let shown = await titles.more(films: askFilms, shows: askShows)
            guard let self else { return }
            let had = together.count
            withAnimation(Motion.quick) {
                if shown.films.count > films.count { films += shown.films.dropFirst(films.count).map(TitleRef.init) }
                if shown.shows.count > shows.count { shows += shown.shows.dropFirst(shows.count).map(TitleRef.init) }
                if shown.together.count > had { together += shown.together.dropFirst(had).map(TitleRef.init) }
                filmsDone = shown.filmsDone; showsDone = shown.showsDone; failure = shown.failure
                loading = false
            }
            task = nil
            if failure == nil, !done, together.count == had { more(films: askFilms, shows: askShows) }
        }
    }
}

/// What a service has: the ten most watched films and series and the rest of them in rows, or one
/// kind of title in a grid (service.tsx).
struct ServiceScreen: View {
    let model: AppModel
    let session: BrowseSession
    let service: StreamingService
    let active: Bool
    @State private var category = ServiceCategory.all[0]
    @State private var models: [String: ServiceModel] = [:]
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @FocusState private var focused: Bool

    private var whole: Bool { category.id == "all" }

    /// The rows of "All". Fewer than ten films or shows are one row without places.
    private struct Row { var key: String; var title: String; var items: [TitleRef]; var ranked = false; var films: Bool }
    private func rows(_ m: ServiceModel) -> [Row] {
        func part(_ list: [TitleRef], films: Bool) -> [Row] {
            let name = ["name": service.name], key = films ? "films" : "shows"
            if list.isEmpty { return [] }
            if list.count < 10 { return [Row(key: key, title: films ? tr("Movies on {name}", name) : tr("Series on {name}", name), items: list, films: films)] }
            let top = Row(key: key + "-top", title: films ? tr("Top 10 Movies on {name}", name) : tr("Top 10 Series on {name}", name), items: Array(list.prefix(10)), ranked: true, films: films)
            return list.count == 10 ? [top] : [top, Row(key: key + "-more", title: films ? tr("More Movies") : tr("More Series"), items: Array(list.dropFirst(10)), films: films)]
        }
        return part(m.films, films: true) + part(m.shows, films: false)
    }

    var body: some View {
        let shown = models[category.id]
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: lines) { sizes in
            let _ = (shape.columns = sizes.columns)
            header
            ScrollViewReader { proxy in
                ScrollView(.horizontal) {
                    PillPicker(ServiceCategory.all.map { ($0, Self.word($0.label)) }, value: $category).padding(.horizontal, Theme.pageInset).id("categories")
                }
                .scrollIndicators(.never)
                .onAppear { proxy.scrollTo("categories", anchor: .leading) }
            }
            .padding(.bottom, 34)
            Group {
                if let shown { titles(shown, sizes) } else { Color.clear.frame(height: 1) }
            }
            .id(category.id)
            .transition(.opacity)
        }
        .onAppear { nav.onDwell = { id in if let t = title(id) { session.rested(on: t) } } }
        .onChange(of: category, initial: true) { _, c in
            guard models[c.id] == nil else { return }
            let m = ServiceModel(session.browsing.titles(on: service, c))
            models[c.id] = m
            m.more()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(tr("Popular on")).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.inkMuted)
            ServiceMark(service: service, height: CGFloat(52).fitted, width: 420, side: .leading)
            Text(tr("The most-watched movies and series on {name} right now in {region}.", ["name": service.name, "region": region]))
                .font(Typeface.lead).foregroundStyle(Theme.inkMuted).frame(maxWidth: 560, alignment: .leading).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Theme.pageInset)
        .padding(.top, 112).padding(.bottom, 34)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .topLeading) {
            // The service's own colour, faint, from above its mark.
            EllipticalGradient(colors: [Color(css: service.tint).opacity(0.24), .clear], center: UnitPoint(x: 0.28, y: 0), startRadiusFraction: 0, endRadiusFraction: 0.85)
                .frame(height: 420).allowsHitTesting(false).flipsForRightToLeftLayoutDirection(true)
        }
    }

    private var region: String { let r = session.browsing.options.region; return r.isEmpty ? "US" : TileList.countryName(r, r) }

    private func title(_ id: CardID) -> TitleRef? { models[category.id]?.together.first { $0.id == id.item } }

    private func lines() -> [CardNav.Line] {
        guard let m = models[category.id] else { return [] }
        return whole ? rows(m).map { .init(row: $0.key, items: $0.items.map(\.id)) } : [.init(row: "grid", items: m.together.map(\.id), columns: shape.columns)]
    }

    @ViewBuilder private func titles(_ m: ServiceModel, _ sizes: CardSizes) -> some View {
        if let why = m.failure, m.together.isEmpty {
            FailureNote(why: why, model: model) { m.more() }
        } else if m.done, m.together.isEmpty {
            PageNote(symbol: "film.stack", title: tr("Nothing here yet."), text: tr("Nothing matched this filter. Try another category or change your region in Settings."))
        } else if whole {
            VStack(alignment: .leading, spacing: 44) {
                if m.loading {
                    ForEach(0..<3, id: \.self) { _ in RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5) }
                } else {
                    ForEach(Array(rows(m).enumerated()), id: \.element.key) { i, r in
                        TitleRow(model: model, session: session, nav: nav, row: r.key, title: r.title, items: r.items, ranked: r.ranked, sizes: sizes, first: i < 2,
                                 more: r.ranked ? nil : { m.more(films: r.films, shows: !r.films) })
                    }
                }
            }
        } else {
            TitleGridView(model: model, session: session, nav: nav, row: "grid", items: m.together, sizes: sizes, loading: !m.done, more: { m.more() })
        }
    }

    private static func word(_ s: String) -> String { Words.current.text(s) }
    static let words = [
        trKey("All"), trKey("Movies"), trKey("TV Shows"), trKey("Documentaries"), trKey("Animation"), trKey("Kids & Family"), trKey("Reality"), trKey("Action"), trKey("Comedy"),
        trKey("Drama"), trKey("Horror"), trKey("Sci-Fi & Fantasy"), trKey("Thriller"), trKey("Romance"),
    ]
}
