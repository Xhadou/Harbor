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
    /// Weak, and kept for the length of a load: a page may outlast its session (see PeopleModel).
    @ObservationIgnored private weak var session: BrowseSession?
    @ObservationIgnored private var started = false

    init(_ session: BrowseSession, _ filter: TitleFilter, _ kind: String) { self.session = session; self.filter = filter; self.kind = kind }

    func start(_ model: AppModel) {
        guard let session, !started, session.hasKey, !session.isKid else { return }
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
        guard let session, d != decade else { return }
        let next = GridModel(session.browsing.grid(by: filter, kind: kind, decade: d))
        next.more()
        withAnimation(Motion.quick) { decade = d; titles = next }
    }

    /// The National Board of Review's ten films of the year; not for a year with fewer than five.
    private func readHonours(_ year: Int) {
        guard let lists = session?.extras.lists else { return }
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
