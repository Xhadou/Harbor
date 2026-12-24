import HarborKit
import Observation
import SwiftUI

/// What stands around the rows of a studio's, a network's, a country's or a year's page
/// (brand-facts.tsx, brand-rails.tsx, brand-people.tsx, country-canon.tsx, year-top-ten.tsx).
@MainActor
@Observable
final class AroundModel {
    let filter: TitleFilter
    let kind: String
    private(set) var head: BrandHead?
    private(set) var details: AroundDetails?
    private(set) var facts: AroundFacts?
    /// The best title's score on IMDb.
    private(set) var imdb: String?
    private(set) var canon: [TitleRef] = []
    private(set) var honoured: [TitleRef] = []
    private(set) var honours: CuratedList?
    private(set) var decades: [Int] = []
    private(set) var decade: Int?
    private(set) var titles: GridModel?
    @ObservationIgnored private unowned let session: BrowseSession
    @ObservationIgnored private var started = false

    init(_ session: BrowseSession, _ filter: TitleFilter, _ kind: String) { self.session = session; self.filter = filter; self.kind = kind }

    func start(_ model: AppModel) {
        guard !started, session.hasKey, !session.isKid else { return }
        started = true
        let browsing = session.browsing, outside = session.outside, filter = filter, kind = kind
        if case .year(let y) = filter, kind == "movie" { readHonours(y) }
        guard filter.hasFacts else { return }
        Task { let h = await browsing.head(of: filter, kind: kind); withAnimation(Motion.quick) { head = h } }
        Task { let d = await browsing.details(of: filter); withAnimation(Motion.quick) { details = d } }
        if case .country(let iso, _) = filter {
            Task { let c = await browsing.canon(of: iso, kind: kind, over: outside).map(TitleRef.init); withAnimation(Motion.quick) { canon = c } }
        }
        Task {
            guard let f = await browsing.facts(of: filter, kind: kind) else { started = false; return }
            withAnimation(Motion.quick) { facts = f; decades = f.decades(now: browsing.clock.wall().year) }
            if let d = decades.first { pick(d) }
            if let id = f.acclaimed?.imdb, let m = try? await model.meta(TitleRef(id: id, type: kind == "movie" ? "movie" : "series", name: f.acclaimed?.meta.name ?? "")), let r = m.imdbRating, !r.isEmpty {
                withAnimation(Motion.quick) { imdb = r }
            }
        }
    }

    /// The titles of ten years, the popular first.
    func pick(_ d: Int) {
        guard d != decade else { return }
        let next = GridModel(session.browsing.grid(by: filter, kind: kind, decade: d))
        next.more()
        withAnimation(Motion.quick) { decade = d; titles = next }
    }

    /// The National Board of Review's ten films of the year; not for a year with fewer than five.
    private func readHonours(_ year: Int) {
        let lists = session.extras.lists
        Task {
            guard let list = await lists.lists().first(where: { $0.id == "nbr-top-ten" }) else { return }
            let films = await lists.items(list).filter { $0.awardYear == year }.map { TitleRef(list.meta($0)) }
            guard films.count >= 5 else { return }
            withAnimation(Motion.quick) { honours = list; honoured = films }
        }
    }

    // MARK: - What is where, for the keys and the cards

    var grossing: [TitleRef] { kind == "movie" && (facts?.grossing.count ?? 0) >= 3 ? facts!.grossing.map { TitleRef($0.meta) } : [] }
    var longest: [TitleRef] { (facts?.longest.count ?? 0) >= 3 ? facts!.longest.map { TitleRef($0.meta) } : [] }
    var sagas: [SagaItem] { (facts?.sagas.count ?? 0) >= 2 ? SagasModel.items(facts!.sagas) : [] }
    /// A country's faces are another list, which nobody keeps for this app.
    private var hasPeople: Bool { if case .country = filter { false } else { true } }
    var faces: [PersonRef] { hasPeople ? (facts?.faces ?? []).map { PersonRef(number: $0.id, name: $0.name, photo: $0.photo, note: titleCount($0.titles)) } : [] }
    var makers: [PersonRef] {
        hasPeople ? (facts?.makers ?? []).map { p in PersonRef(number: p.id, name: p.name, photo: p.photo, note: [p.job.map { Words.current.text($0) }, titleCount(p.titles)].compactMap { $0 }.joined(separator: " · ")) } : []
    }

    static let jobs = [trKey("Director"), trKey("Creator"), trKey("Series Director"), trKey("Writer")]

    var above: [CardNav.Line] {
        [.init(row: "facts", items: tiles.filter { $0.title != nil }.map(\.id)), .init(row: "chips", items: chips.filter { $0.go != nil }.map(\.id)),
         .init(row: "honoured", items: honoured.map(\.id)), .init(row: "canon", items: canon.map(\.id))].filter { !$0.items.isEmpty }
    }

    var below: [CardNav.Line] {
        [.init(row: "grossing", items: grossing.map(\.id)), .init(row: "sagas", items: sagas.map(\.id)), .init(row: "longest", items: longest.map(\.id)),
         .init(row: "faces", items: faces.map(\.id)), .init(row: "makers", items: makers.map(\.id)), .init(row: "decades", items: decades.map(String.init)),
         .init(row: "decade", items: titles?.items.map(\.id) ?? [])].filter { !$0.items.isEmpty }
    }

    func title(_ id: CardID) -> TitleRef? {
        let row: [TitleRef] = switch id.row {
        case "honoured": honoured
        case "canon": canon
        case "grossing": grossing
        case "longest": longest
        case "decade": titles?.items ?? []
        default: []
        }
        return row.first { $0.id == id.item }
    }

    // MARK: - Facts

    struct Tile: Identifiable { let id: String; let value: String; let label: String; var note: String?; var title: TitleRef? }

    var tiles: [Tile] {
        guard let f = facts else { return [] }
        let tv = kind == "tv"
        func about(_ id: String, _ value: String, _ label: String, _ t: AroundTitle) -> Tile { Tile(id: id, value: value, label: label, note: t.meta.name, title: TitleRef(t.meta)) }
        var out: [Tile] = []
        if let t = f.first, let y = t.year { out.append(about("first", String(y), tv ? tr("First aired") : tr("First release"), t)) }
        if !tv, f.gross > 0 { out.append(Tile(id: "gross", value: Self.money(f.gross), label: tr("Combined box office"), note: tr("Top {n} titles", ["n": f.grossing.count]))) }
        if !tv, let t = f.grossing.first { out.append(about("top", Self.money(t.revenue), tr("Highest-grossing"), t)) }
        if let t = f.longest.first { out.append(about("longest", tr("{n} episodes", ["n": t.episodes]), tr("Longest-running"), t)) }
        if tv, !f.titles.isEmpty { out.append(Tile(id: "onair", value: String(f.onAir), label: tr("Still on air"), note: tr("of {n} top shows", ["n": f.titles.count]))) }
        if let t = f.acclaimed { out.append(about("acclaimed", "★ " + (imdb ?? String(format: "%.1f", t.rating ?? 0)), imdb == nil ? tr("Most acclaimed") : tr("Highest rated on IMDb"), t)) }
        return out
    }

    struct Chip: Identifiable { let id: String; let text: String; var go: Go? }
    enum Go { case page(TitleFilter, String), site(URL) }

    var chips: [Chip] {
        var out: [Chip] = []
        if let d = details {
            if let c = d.country { out.append(Chip(id: "country", text: TileList.countryName(c, c))) }
            if let h = d.headquarters { out.append(Chip(id: "seat", text: tr("Based in {city}", ["city": h]))) }
            if let p = d.parent, case .studio(_, let name) = p { out.append(Chip(id: "parent", text: tr("Part of {parent}", ["parent": name]), go: .page(p, "movie"))) }
            if let h = d.homepage, let url = URL(string: h), ["http", "https"].contains(url.scheme?.lowercased()) { out.append(Chip(id: "site", text: tr("Website"), go: .site(url))) }
        }
        for g in facts?.genres ?? [] {
            if let id = kind == "movie" ? Genres.movieId(g) : Genres.tvId(g) { out.append(Chip(id: "g\(id)", text: GenreNames.shown(g), go: .page(.genre(id: id, name: g), kind))) }
        }
        return out
    }

    static func money(_ n: Int) -> String {
        Double(n).formatted(.currency(code: "USD").notation(.compactName).precision(.fractionLength(0...1)).locale(Locale(identifier: Words.current.language)))
    }
}

/// Over the page's rows.
struct AroundTop: View {
    let model: AppModel
    let session: BrowseSession
    let around: AroundModel
    let nav: CardNav
    let sizes: CardSizes

    var body: some View {
        let tiles = around.tiles, chips = around.chips
        if !tiles.isEmpty || !chips.isEmpty {
            VStack(alignment: .leading, spacing: 16) {
                if !tiles.isEmpty {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(maximum: 236), spacing: 12, alignment: .top), count: columns(tiles.count)), alignment: .leading, spacing: 12) {
                        ForEach(tiles) { t in
                            if let title = t.title {
                                CardButton(id: CardID(row: "facts", item: t.id), nav: nav, press: { rect in model.open(title, from: rect.map { PageOrigin(rect: $0, art: title.poster) }) }) { FactTile(tile: t, lit: $0) }
                            } else { FactTile(tile: t, lit: false) }
                        }
                    }
                }
                if !chips.isEmpty {
                    FlowLine(spacing: 8) {
                        ForEach(chips) { c in
                            if let go = c.go {
                                CardButton(id: CardID(row: "chips", item: c.id), nav: nav, press: { follow(go, $0) }) { FactChip(text: c.text, opens: true, lit: $0) }
                            } else { FactChip(text: c.text, opens: false, lit: false) }
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.pageInset)
            .transition(.opacity)
        }
        if let list = around.honours {
            TitleRow(model: model, session: session, nav: nav, row: "honoured", title: Words.current.text(list.curator), kicker: tr("Top ten films of {year}", ["year": year]), items: around.honoured, sizes: sizes, first: true,
                     all: { model.open(.curated(list.id), from: nil) })
                .transition(.opacity)
        }
        if !around.canon.isEmpty {
            TitleRow(model: model, session: session, nav: nav, row: "canon", title: tr("The canon"),
                     kicker: around.kind == "tv" ? tr("The series that carried {name} beyond its own borders", ["name": name]) : tr("The films that carried {name} beyond its own borders", ["name": name]),
                     items: around.canon, sizes: sizes, first: true)
                .transition(.opacity)
        }
    }

    /// All in one line, or in two of the same length: never one left over on its own.
    private func columns(_ n: Int) -> Int {
        CGFloat(n) * 184 <= sizes.available - Theme.pageInset ? n : max(2, (n + 1) / 2)
    }

    private var year: Int { if case .year(let y) = around.filter { y } else { 0 } }
    private var name: String { if case .country(let iso, let n) = around.filter { TileList.countryName(iso, n) } else { "" } }

    private func follow(_ go: AroundModel.Go, _ rect: CGRect?) {
        switch go {
        case .page(let f, let kind): model.open(.list(.filter(f, kind: kind)), from: rect.map { PageOrigin(rect: $0, art: nil) })
        case .site(let url): NSWorkspace.shared.open(url)
        }
    }
}

/// Under them.
struct AroundRest: View {
    let model: AppModel
    let session: BrowseSession
    let around: AroundModel
    let nav: CardNav
    let sizes: CardSizes
    /// The studio's, the network's or the country's.
    let name: String

    var body: some View {
        let facts = around.facts
        if !around.grossing.isEmpty, let facts {
            TitleRow(model: model, session: session, nav: nav, row: "grossing", title: tr("Top grossing"), kicker: tr("Box office champions"), items: around.grossing, sizes: sizes,
                     captions: words(facts.grossing.enumerated().map { ($1, "#\($0 + 1) · \(AroundModel.money($1.revenue))") }))
        }
        if !around.sagas.isEmpty { franchises }
        if !around.longest.isEmpty, let facts {
            TitleRow(model: model, session: session, nav: nav, row: "longest", title: tr("Marathon material"), kicker: tr("The longest-running shows on {name}", ["name": name]), items: around.longest, sizes: sizes,
                     captions: words(facts.longest.map { ($0, "\(tr("{n} episodes", ["n": $0.episodes])) · \(tr("{n} seasons", ["n": $0.seasons]))") }))
        }
        people("faces", tr("Faces of {name}", ["name": name]), tr("The actors who appear most across {name} titles", ["name": name]), around.faces)
        people("makers", tr("Behind the camera"), tr("The directors and creators {name} works with most", ["name": name]), around.makers)
        if let titles = around.titles { decades(titles) }
    }

    private func words(_ l: [(AroundTitle, String)]) -> [String: String] { Dictionary(l.map { (TitleRef($0.meta).id, $1) }) { a, _ in a } }

    private var franchises: some View {
        let picture = (sizes.wide * 9 / 16).rounded(), sagas = session.sagas
        return RowSlot(id: "sagas", height: 22 + CardSizes.headGap + picture + 8 + CardSizes.words) {
            VStack(alignment: .leading, spacing: CardSizes.headGap) {
                RowHeading(title: tr("Franchises"), kicker: tr("The universes {name} built", ["name": name]))
                Strip(row: "sagas", items: around.sagas, nav: nav, cell: sizes.wide, height: picture + 8 + CardSizes.words) { s, rect in
                    model.open(.saga(s.saga), from: rect.map { PageOrigin(rect: $0, art: sagas.art(s.saga), aspect: 9 / 16) })
                } card: { s, _, lit in SagaCard(saga: s, sagas: sagas, width: sizes.wide, lit: lit) }
            }
        }
    }

    @ViewBuilder private func people(_ row: String, _ title: String, _ kicker: String, _ list: [PersonRef]) -> some View {
        if !list.isEmpty {
            RowSlot(id: row, height: 22 + CardSizes.headGap + sizes.person + 10 + CardSizes.words) {
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    RowHeading(title: title, kicker: kicker)
                    Strip(row: row, items: list, nav: nav, cell: sizes.person, height: sizes.person + 10 + CardSizes.words, spacing: 20) { p, rect in
                        model.open(.person(p), from: rect.map { PageOrigin(rect: $0, art: p.photo, aspect: 1, round: true) })
                    } card: { p, _, lit in PersonCard(name: p.name, caption: p.note, photo: p.photo, width: sizes.person, lit: lit) }
                }
            }
        }
    }

    private func decades(_ titles: GridModel) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            RowHeading(title: tr("Through the decades"))
            FlowLine(spacing: 8) {
                ForEach(around.decades, id: \.self) { d in
                    CardButton(id: CardID(row: "decades", item: String(d)), nav: nav, press: { _ in around.pick(d) }) { FactChip(text: "\(String(d))s", opens: true, lit: $0, on: around.decade == d) }
                }
            }
            .padding(.horizontal, Theme.pageInset)
            Group {
                if titles.items.isEmpty {
                    if titles.done { Text(tr("Nothing here yet.")).font(.system(size: 14)).foregroundStyle(Theme.inkSubtle).padding(.horizontal, Theme.pageInset) } else { RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5) }
                } else if let d = around.decade {
                    TitleRow(model: model, session: session, nav: nav, row: "decade", title: "\(String(d))s", items: titles.items, sizes: sizes, first: true, more: titles.more)
                }
            }
            .id(around.decade)
            .transition(.opacity)
        }
    }
}

private struct FactTile: View {
    let tile: AroundModel.Tile
    let lit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(tile.value).font(.system(size: 24, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink).contentTransition(.numericText()).minimumScaleFactor(0.7).frame(height: 29)
            Text(tile.label).font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.inkSubtle)
            Text(tile.note ?? " ").font(.system(size: 13)).foregroundStyle(lit ? Theme.ink : Theme.inkMuted)
        }
        .lineLimit(1)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .background(lit ? Theme.fill : Theme.fillWell, in: .rect(cornerRadius: 14))
        .animation(Motion.quick, value: lit)
        .accessibilityElement(children: .combine)
    }
}

private struct FactChip: View {
    let text: String
    let opens: Bool
    let lit: Bool
    var on = false

    var body: some View {
        Text(text)
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(on ? Color.black : opens ? Theme.ink : Theme.inkMuted)
            .lineLimit(1)
            .padding(.horizontal, opens ? 14 : 2)
            .frame(height: 32)
            .background(on ? AnyShapeStyle(Theme.ink) : opens ? AnyShapeStyle(lit ? Theme.fill : Theme.fillWell) : AnyShapeStyle(.clear), in: .capsule)
            .animation(Motion.quick, value: lit)
            .animation(Motion.quick, value: on)
    }
}
