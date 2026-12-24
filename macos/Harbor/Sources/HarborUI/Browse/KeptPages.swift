import AppKit
import HarborKit
import SwiftUI

/// A page that began with nothing on it keeps its heading's place.
private struct WebLink: View {
    let model: AppModel
    let title: String
    let url: String

    var body: some View {
        if let to = URL(string: url), to.scheme == "https" {
            Button { NSWorkspace.shared.open(to) } label: { Label(title, systemImage: "arrow.up.forward.square") }.buttonStyle(PillButton()).linkMenu(model, to)
        }
    }
}

/// A list someone keeps: its first pictures side by side behind its name, then every title
/// (curated-list.tsx).
struct CuratedScreen: View {
    let model: AppModel
    let session: BrowseSession
    let id: String
    let active: Bool
    @State private var items: [CuratedList.Item] = []
    @State private var notes: [String: RegistryNote] = [:]
    @State private var years: [String: Int] = [:]
    @State private var sort = CuratedList.Sort.order
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @FocusState private var focused: Bool

    private var list: CuratedList? { session.extras.kept(id) }
    private var shown: [CuratedList.Item] { CuratedList.sorted(items, sort) }

    var body: some View {
        let shown = shown, prose = list?.isProse == true
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: {
            prose ? shown.map { .init(row: "entry-\($0.id)", items: [$0.id]) } : [.init(row: "titles", items: shown.map(\.id), columns: shape.columns)]
        }) { sizes in
            let _ = (shape.columns = sizes.columns)
            if let list {
                header(list, sizes)
                SortMenu(options: [(.order, Self.order(list.ordering)), (.title, tr("A-Z")), (.newest, tr("Newest")), (.oldest, tr("Oldest"))], value: $sort)
                    .padding(.horizontal, Theme.pageInset).padding(.top, 30).padding(.bottom, 22)
                Group {
                    if prose {
                        LazyVStack(alignment: .leading, spacing: 34) { ForEach(shown) { entry(list, $0, sizes) } }.padding(.horizontal, Theme.pageInset)
                    } else {
                        TitleGridView(model: model, session: session, nav: nav, row: "titles", items: shown.map { TitleRef(list.meta($0)) }, sizes: sizes, badges: list.badges(shown))
                    }
                }
                .id(sort)
                .transition(.opacity)
            }
        }
        .animation(Motion.quick, value: sort)
        .task {
            guard items.isEmpty, let list else { return }
            // The first titles are known at once, so the page doesn't open empty.
            items = list.head
            let lists = session.extras.lists
            if list.isProse { let r = await lists.registry(); (notes, years) = (r.notes, r.years) }
            items = await lists.items(list)
        }
    }

    static func order(_ o: CuratedList.Ordering) -> String {
        switch o { case .ranked: tr("Ranked"); case .spine: tr("Spine order"); case .awarded: tr("By year"); case .unordered: tr("As listed") }
    }

    private func header(_ list: CuratedList, _ sizes: CardSizes) -> some View {
        let columns = 6, w = (sizes.available + Theme.pageInset) / CGFloat(columns), h = (w * 9 / 16).rounded(), pictures = Array(list.backdrops.prefix(18))
        let tall = max(h * 2.6, 380)
        return ZStack(alignment: .bottomLeading) {
            LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: 0), count: columns), spacing: 0) {
                ForEach(Array(pictures.enumerated()), id: \.offset) { _, p in CardPicture(p, width: w, height: h).frame(width: w, height: h).clipped() }
            }
            .frame(width: w * CGFloat(columns), height: tall, alignment: .top)
            .clipped()
            .opacity(0.5)
            LinearGradient(stops: [.init(color: Theme.canvas, location: 0), .init(color: Theme.canvas.opacity(0.78), location: 0.42), .init(color: Theme.canvas.opacity(0.25), location: 1)], startPoint: .bottom, endPoint: .top)
            LinearGradient(colors: [Theme.canvas.opacity(0.7), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.75, y: 0.5))
            VStack(alignment: .leading, spacing: 10) {
                if let logo = list.logo { OneColourMark(name: logo, width: 150, height: 34, colour: Theme.ink, side: .leading).padding(.bottom, 4) }
                Text(Words.current.text(list.curator)).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                Text(list.shownTitle).font(.system(size: 40, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.7)
                Text(Words.current.text(list.blurb)).font(Typeface.lead).lineSpacing(2).foregroundStyle(Theme.ink.opacity(0.85)).frame(maxWidth: 640, alignment: .leading)
                HStack(spacing: 14) {
                    Text([list.published.map(String.init), tr("{n} titles", ["n": counted(list.count)]), tr("Snapshot {date}", ["date": Self.day(list.snapshot)])].compactMap { $0 }.joined(separator: " · "))
                        .font(Typeface.body).foregroundStyle(Theme.inkMuted)
                    if let s = list.source { WebLink(model: model, title: s.name, url: s.url) }
                }
                .padding(.top, 4)
            }
            .padding(.horizontal, Theme.pageInset)
        }
        .frame(height: tall)
    }

    private static func day(_ s: String) -> String {
        guard let d = try? Date(s, strategy: .iso8601.year().month().day()) else { return s }
        var style = Date.FormatStyle(date: .abbreviated, time: .omitted, locale: Locale(identifier: Words.current.language))
        style.timeZone = .gmt
        return d.formatted(style)
    }

    /// A film with what the registry says of it (registry-entry.tsx).
    private func entry(_ list: CuratedList, _ i: CuratedList.Item, _ sizes: CardSizes) -> some View {
        let t = TitleRef(list.meta(i)), w = min(sizes.gridPoster, 170), n = notes[i.imdb], row = "entry-\(i.id)"
        return HStack(alignment: .top, spacing: 26) {
            CardButton(id: CardID(row: row, item: i.id), nav: nav, press: { rect in model.open(t, from: rect.map { PageOrigin(rect: $0, art: t.poster) }) }) { lit in
                PosterPicture(title: t, width: w, height: w * 1.5).frame(width: w, height: w * 1.5).background(Theme.elevated).clipShape(.rect(cornerRadius: 10)).lift(lit, width: w)
            }
            .panelMenu { TitleMenu(model: model, session: session, title: t) }
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(verbatim: i.title).font(.system(size: 22, weight: .semibold)).foregroundStyle(Theme.ink)
                    if let y = n?.years ?? i.year.map(String.init) { Text(verbatim: y).font(Typeface.lead).foregroundStyle(Theme.inkSubtle) }
                }
                if let y = years[i.imdb] ?? i.awardYear { Text(tr("Inducted {year}", ["year": String(y)])).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
                if let text = n?.note ?? i.note { Text(verbatim: text).font(Typeface.lead).lineSpacing(4).foregroundStyle(Theme.ink.opacity(0.88)).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) }
                if let crew = n?.crew, !crew.isEmpty {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(tr("Credits")).font(Typeface.small).foregroundStyle(Theme.inkSubtle)
                        ForEach(Array(crew.enumerated()), id: \.offset) { _, c in
                            HStack(alignment: .firstTextBaseline, spacing: 12) {
                                Text(Words.current.text(c.role)).foregroundStyle(Theme.inkMuted).frame(width: 150, alignment: .leading)
                                Text(verbatim: c.names.joined(separator: ", ")).foregroundStyle(Theme.ink)
                            }
                            .font(Typeface.body)
                        }
                    }
                    .padding(.top, 6)
                }
                if let e = n?.essay { WebLink(model: model, title: e.by.map { tr("Essay by {name}", ["name": $0]) } ?? tr("Essay from the Library"), url: e.url).padding(.top, 4) }
            }
            .frame(maxWidth: 720, alignment: .leading)
            Spacer(minLength: 0)
        }
        .id(row)
    }
}

/// Every studio or network there is (brands.tsx).
struct BrandsScreen: View {
    let model: AppModel
    let session: BrowseSession
    let active: Bool
    @State private var kind: Brand.Kind
    @State private var all: [Brand] = []
    @State private var sort = Brand.Sort.popular
    @State private var country: String?
    @State private var text = ""
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @FocusState private var focused: Bool
    @FocusState private var searching: Bool

    init(model: AppModel, session: BrowseSession, kind: Brand.Kind, active: Bool) {
        (self.model, self.session, self.active) = (model, session, active)
        _kind = State(initialValue: kind)
    }

    var body: some View {
        let shown = Brand.sorted(all, sort, country: country, text: text)
        UnderPage(model: model, nav: nav, active: active && !searching, focused: $focused, lines: { [.init(row: "brands", items: shown.map(\.id), columns: shape.columns)] }) { sizes in
            let n = sizes.wideColumns, w = sizes.gridWide
            let _ = (shape.columns = n)
            PageHeading(title: kind == .studio ? tr("All studios") : tr("All networks"), note: tr("The studios and networks behind what you watch, ranked by what people are watching now."), under: true) {
                PageSearchField(prompt: kind == .studio ? tr("Search studios") : tr("Search networks"), text: $text, focus: $searching).frame(width: 260)
            }
            HStack(spacing: 10) {
                PillPicker([(.studio, tr("Studios")), (.network, tr("Networks"))], value: $kind)
                SortMenu(options: [(.popular, tr("Most popular")), (.titles, tr("Most titles")), (.rated, tr("Highest rated")), (.alpha, tr("A to Z"))], value: $sort)
                ChoiceMenu(title: tr("Any country"), none: tr("Any country"), options: Brand.countries(all).map { ($0, TileList.countryName($0, $0)) }, value: $country)
            }
            .padding(.horizontal, Theme.pageInset).padding(.top, 22).padding(.bottom, 26)
            if shown.isEmpty, !all.isEmpty {
                PageNote(symbol: "building.2", title: tr("Nothing matches those filters yet."), text: text)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: CardSizes.gridGap, alignment: .top), count: n), alignment: .leading, spacing: 22) {
                    ForEach(shown) { b in
                        CardButton(id: CardID(row: "brands", item: b.id), nav: nav, press: { rect in model.open(.list(.brand(b)), from: rect.map { PageOrigin(rect: $0, art: nil, aspect: 0.8) }) }) { lit in
                            BrandTile(brand: b, width: w, lit: lit)
                        }
                    }
                }
                .padding(.horizontal, Theme.pageInset)
                .id("brands")
                .transition(.opacity)
            }
        }
        .task(id: kind) {
            let found = await session.extras.lists.brands(kind, all: true)
            withAnimation(Motion.quick) { all = found; country = nil }
        }
    }
}

/// An award: the films that won it and the people who won most, or everyone year by year
/// (award.tsx, award-list.tsx).
struct AwardScreen: View {
    let model: AppModel
    let session: BrowseSession
    let award: Award
    let active: Bool
    private enum Tab: Hashable { case gallery, list }
    @State private var tab = Tab.gallery
    @State private var films: [TitleRef] = []
    @State private var people: [AwardWinner] = []
    @State private var known: [String: PersonHit] = [:]
    @State private var history: [AwardHistory] = []
    @State private var ready = false
    @State private var whole = false
    @State private var decade: Int?
    @State private var year: Int?
    @State private var text = ""
    @State private var nav = CardNav()
    @State private var shape = GridShape()
    @FocusState private var focused: Bool
    @FocusState private var searching: Bool

    /// Three full lines of them.
    private var few: Int { shape.columns * 3 }
    private var shownFilms: [TitleRef] { whole ? films : Array(films.prefix(few)) }
    private static let roles: [AwardWinner.Role] = [.actor, .director, .writer]

    private struct Face: Identifiable, Equatable { let hit: PersonHit; let winner: AwardWinner; var id: String { "\(hit.id)" } }
    private func faces(_ role: AwardWinner.Role) -> [Face] {
        var seen: Set<Int> = []
        return people.filter { $0.role == role }.compactMap { w in known["\(role.rawValue)\(w.name)"].flatMap { seen.insert($0.id).inserted ? Face(hit: $0, winner: w) : nil } }
    }

    var body: some View {
        // An anime ceremony's winners are names alone, without posters to show: only the list.
        let tab = award.isAnime ? .list : tab, films = films, whole = whole
        let groups = tab == .list ? AwardHistory.filtered(history, decade: decade, year: year, text: text, naming: award.isAnime) : []
        UnderPage(model: model, nav: nav, active: active && !searching, focused: $focused, lines: {
            tab == .gallery ? [.init(row: "films", items: (whole ? films : Array(films.prefix(shape.columns * 3))).map(\.id), columns: shape.columns)] + Self.roles.map { r in .init(row: r.rawValue, items: faces(r).map(\.id)) }
                : groups.map { g in .init(row: Self.row(g), items: g.winners.map { "\($0.id)" }, columns: shape.lists) }
        }) { sizes in
            let _ = (shape.columns = sizes.columns, shape.lists = award.isAnime && sizes.available >= 760 ? 2 : 1)
            header
            HStack(spacing: 12) {
                if award.isAnime {
                    ScrollView(.horizontal) { PillPicker([(nil, tr("All years"))] + years.map { (Optional($0), String($0)) }, value: $year) }
                        .scrollIndicators(.never).followsPick().clipShape(.capsule)
                } else {
                    PillPicker([(.gallery, tr("Gallery")), (.list, tr("Full list"))], value: $tab)
                }
                Spacer(minLength: 8)
                if tab == .list { PageSearchField(prompt: award.isAnime ? tr("Search winners or categories…") : tr("Search by recipient or title…"), text: $text, focus: $searching).frame(width: 300).transition(.opacity) }
            }
            .padding(.horizontal, Theme.pageInset).padding(.top, 30).padding(.bottom, 26)
            Group {
                switch tab {
                case .gallery: gallery(sizes)
                case .list: list(groups)
                }
            }
            .transition(.opacity)
        }
        .task { await load() }
    }

    private func load() async {
        guard !ready else { return }
        let awards = session.extras.history
        let found = await awards.summary(award)
        withAnimation(Motion.quick) { films = found.films.map(TitleRef.init); people = found.people; ready = true }
        history = await awards.history(award)
        guard session.hasKey else { return }
        // A few at a time, in the order they are shown.
        let browsing = session.browsing
        for start in stride(from: 0, to: people.count, by: 8) {
            let some = people[start..<min(start + 8, people.count)]
            let hits = await withTaskGroup(of: (String, PersonHit?).self) { group in
                for w in some { group.addTask { ("\(w.role.rawValue)\(w.name)", try? await browsing.person(named: w.name, role: w.role)) } }
                var out: [String: PersonHit] = [:]
                for await (k, h) in group { if let h { out[k] = h } }
                return out
            }
            guard !Task.isCancelled else { return }
            withAnimation(Motion.quick) { known.merge(hits) { $1 } }
        }
    }

    private var header: some View {
        HStack(spacing: 28) {
            if award.isAnime { CeremonyLogo(award: award, width: 220, height: 84) } else { LaurelMark(award: award, size: 150) }
            VStack(alignment: .leading, spacing: 8) {
                Text(award.isAnime ? tr("Anime award") : award.shorthand).font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.inkMuted)
                Text(Words.current.text(award.title)).font(.system(size: 40, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.7)
                Text(award.isAnime ? animeNote : [tr("Founded {year}", ["year": String(award.founded)]), tr("{n} years", ["n": Calendar.current.component(.year, from: .now) - award.founded])].joined(separator: " · "))
                    .font(Typeface.lead).foregroundStyle(Theme.inkMuted)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.pageInset)
        .padding(.top, 76)
    }

    /// "214 recorded winners · 2017–2026"
    private var animeNote: String {
        let years = history.flatMap(\.winners).map(\.year)
        guard let first = years.min(), let last = years.max() else { return " " }
        return "\(counted(years.count)) \(tr("recorded winners")) · \(first)–\(last)"
    }

    @ViewBuilder private func gallery(_ sizes: CardSizes) -> some View {
        VStack(alignment: .leading, spacing: 44) {
            if !ready || !films.isEmpty {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        Text(tr("Winning films & shows")).font(Typeface.heading).foregroundStyle(Theme.ink)
                        Spacer()
                        if !whole, films.count > few {
                            Button(tr("View all {n} winners", ["n": films.count])) { withAnimation(Motion.quick) { whole = true } }.buttonStyle(PillButton())
                        }
                    }
                    .padding(.horizontal, Theme.pageInset)
                    TitleGridView(model: model, session: session, nav: nav, row: "films", items: shownFilms, sizes: sizes, loading: !ready)
                }
            }
            if session.hasKey {
                ForEach(Self.roles, id: \.self) { role in
                    if people.contains(where: { $0.role == role }) { row(role, sizes) }
                }
            } else if ready, films.isEmpty {
                PageNote(symbol: "laurel.leading", title: tr("No winners are catalogued for this award yet."), text: tr("Add a TMDB key in Settings to unlock posters and the artists behind this award."))
            } else if ready {
                Text(tr("Add a TMDB key in Settings to unlock posters and the artists behind this award.")).font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.horizontal, Theme.pageInset)
            }
        }
    }

    private func row(_ role: AwardWinner.Role, _ sizes: CardSizes) -> some View {
        let w = sizes.person, height = sizes.people, items = faces(role)
        let title = switch role { case .actor: tr("Celebrated actors"); case .director: tr("Acclaimed directors"); case .writer: tr("Honored writers") }
        return VStack(alignment: .leading, spacing: CardSizes.headGap) {
            RowHeading(title: title)
            ZStack(alignment: .topLeading) {
                if items.isEmpty {
                    HStack(spacing: Theme.rowGap) { ForEach(0..<8, id: \.self) { _ in RoundedRectangle(cornerRadius: Theme.cardRadius).fill(Theme.elevated.opacity(0.5)).frame(width: w, height: PersonCard.tall(w)) } }
                        .padding(.horizontal, Theme.pageInset).frame(width: sizes.available + Theme.pageInset, height: height, alignment: .topLeading).clipped().transition(.opacity)
                } else {
                    Strip(row: role.rawValue, items: items, nav: nav, cell: w, height: height) { f, rect in
                        model.open(.person(PersonRef(number: f.hit.id, name: f.hit.name, photo: f.hit.photo)), from: rect.map { PageOrigin(rect: $0, art: f.hit.photo) })
                    } card: { f, _, lit in
                        PersonCard(name: f.hit.name, caption: f.winner.wins > 1 ? tr("{n} wins", ["n": f.winner.wins]) : f.winner.work, photo: f.hit.photo, width: w, lit: lit)
                    }
                    .transition(.opacity)
                }
            }
            .frame(height: height, alignment: .topLeading)
        }
        .id(role.rawValue)
    }

    // MARK: Year by year

    private var years: [Int] { Set(history.flatMap(\.winners).map(\.year)).sorted(by: >) }
    private var decades: [Int] { Set(history.flatMap(\.winners).map { $0.year / 10 * 10 }).sorted(by: >) }

    @ViewBuilder private func list(_ groups: [AwardHistory]) -> some View {
        VStack(alignment: .leading, spacing: 34) {
            if !history.isEmpty, !award.isAnime {
                ScrollView(.horizontal) {
                    PillPicker([(nil, tr("All years"))] + decades.map { (Optional($0), "\($0)s") }, value: $decade).padding(.horizontal, Theme.pageInset)
                }
                .scrollIndicators(.never).followsPick()
            }
            if history.isEmpty, ready {
                PageNote(symbol: "laurel.leading", title: tr("No winners are catalogued for this award yet."), text: "")
            } else if groups.isEmpty, ready {
                PageNote(symbol: "magnifyingglass", title: tr("No winners match these filters."), text: "", action: (tr("Clear filters"), { withAnimation(Motion.quick) { text = ""; decade = nil; year = nil } }))
            }
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(groups) { g in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(Words.current.text(g.category.name)).font(Typeface.heading).foregroundStyle(Theme.ink)
                        if award.isAnime { Text(tr(g.winners.count == 1 ? "{n} winner" : "{n} winners", ["n": g.winners.count])).font(Typeface.body).foregroundStyle(Theme.inkSubtle) }
                    }
                    .padding(.top, 26).padding(.bottom, 10)
                    // Lines of their own rather than a grid, which would draw every one at once. A lazy
                    // stack leaves lines blank whose ids come up again under another heading.
                    ForEach(stride(from: 0, to: g.winners.count, by: shape.lists).map { WinnerLine(id: "\(g.id) \($0)", winners: Array(g.winners[$0..<min($0 + shape.lists, g.winners.count)])) }) { l in
                        HStack(alignment: .top, spacing: 40) {
                            ForEach(l.winners) { winner($0, g).frame(maxWidth: .infinity, alignment: .leading) }
                            if l.winners.count < shape.lists { Color.clear.frame(maxWidth: .infinity, maxHeight: 1) }
                        }
                    }
                }
            }
            .padding(.horizontal, Theme.pageInset)
        }
    }

    private struct WinnerLine: Identifiable { let id: String; let winners: [AwardHistory.Winner] }

    private static func row(_ g: AwardHistory) -> String { "list-\(g.id)" }

    private func winner(_ w: AwardHistory.Winner, _ g: AwardHistory) -> some View {
        let others = w.recipients.filter { $0 != w.work }
        let id = CardID(row: Self.row(g), item: "\(w.id)"), lit = nav.lit(id).on
        let page = w.imdb.flatMap { i in ["tt", "kitsu:", "anilist:"].contains(where: i.hasPrefix) ? i : nil }
        let act = { if let page { open(page, w.work, w.year, award.isAnime ? !g.isFilm : g.isSeries) } }
        let _ = nav.pressing(id, act)
        return HStack(alignment: .firstTextBaseline, spacing: 22) {
            Text(verbatim: String(w.year)).monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 46, alignment: .leading)
            VStack(alignment: .leading, spacing: 3) {
                let name = Text(verbatim: w.work).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink).underline(lit && page != nil, color: Theme.ink.opacity(0.5))
                if page != nil {
                    Button(action: act) { name.multilineTextAlignment(.leading).contentShape(Rectangle()) }.buttonStyle(.plain).onHover { nav.hover(id, $0) }.accessibilityAddTraits(.isLink)
                } else { name }
                if !others.isEmpty { Text(verbatim: others.joined(separator: ", ")).foregroundStyle(Theme.inkMuted) }
                if !w.nominees.isEmpty {
                    Text(tr("Nominees") + ": " + w.nominees.map(\.title).joined(separator: ", ")).font(Typeface.small).foregroundStyle(Theme.inkSubtle).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
        .font(Typeface.body)
        .padding(.vertical, 9)
        .id(id.key)
    }

    private func open(_ id: String, _ name: String, _ year: Int, _ series: Bool) {
        // An anime's prize is often of the year after it.
        model.open(TitleRef(Meta(id: id, type: series ? "series" : "movie", name: name, poster: id.hasPrefix("tt") ? "https://images.metahub.space/poster/small/\(id)/img" : nil, releaseInfo: award.isAnime ? nil : String(year))))
    }
}
