import HarborKit
import Observation
import SwiftUI

@MainActor
@Observable
final class PersonModel {
    enum State: Equatable { case loading, ready, missing, failed(BrowseFailure) }

    /// Opened by a link, it has a number alone until the page is here.
    private(set) var ref: PersonRef
    private(set) var state = State.loading
    private(set) var page: PersonPage?
    private(set) var rank: Int?
    private var imdb: [String: Double] = [:]
    private(set) var knownFor = Credits()
    private(set) var best = Credits()
    private(set) var others: [PersonRef] = []
    private(set) var work: [(group: FilmographyGroup, credits: Credits)] = []
    private(set) var counts: (total: Int, shown: Int) = (0, 0)
    private(set) var seen: (seen: Int, of: Int)?
    private(set) var bio: [PersonPage.BioPart] = []
    private(set) var awards: [PersonAward] = []
    var sort = FilmographySort.popularity { didSet { arrange() } }
    var minRating = 0.0 { didSet { arrange() } }

    /// Credits as a row of cards: each title once, with everything they did on it under it.
    struct Credits: Equatable {
        var items: [TitleRef] = []
        var roles: [String: String] = [:]

        init() {}
        init(_ credits: [PersonCredit]) {
            for c in credits {
                let id = c.meta.id, role = c.role?.trimmingCharacters(in: .whitespaces) ?? ""
                if let had = roles[id] {
                    if !role.isEmpty, !had.components(separatedBy: ", ").contains(role) { roles[id] = had.isEmpty ? role : had + ", " + role }
                } else {
                    items.append(TitleRef(c.meta))
                    roles[id] = role
                }
            }
            for t in items where roles[t.id]?.isEmpty == true { roles[t.id] = t.releaseInfo }
        }
    }

    init(_ ref: PersonRef) { self.ref = ref }

    struct Fact: Identifiable { let id: String; let text: String; var hint: String?; var site: URL? }

    /// "3 March 1970 (56)", "Berlin": the day and the place lead to others born then and there
    /// (person-meta-links.tsx).
    var facts: [Fact] {
        guard let p = page else { return [] }
        func day(_ s: String?) -> String? { s.flatMap { Days.long($0) } }
        var out: [Fact] = []
        if let b = day(p.born) { out.append(Fact(id: "born", text: p.died == nil ? (p.age().map { "\(b) (\($0))" } ?? b) : b, hint: tr("See others born this day"), site: p.sameDay)) }
        if let d = day(p.died) { out.append(Fact(id: "died", text: tr("Died {date}", ["date": d]) + (p.age().map { " (\($0))" } ?? ""))) }
        if let place = p.place { out.append(Fact(id: "place", text: place, hint: tr("See others from this place"), site: p.samePlace)) }
        return out
    }

    /// Said under each of their best: its score at IMDb, else TMDB's, and the part.
    var bestWords: [String: String] {
        best.roles.reduce(into: [:]) { out, r in
            let score = imdb[r.key].map { CardScore(.imdb, $0).caption } ?? page?.topPerformances.first { $0.meta.id == r.key }?.listed.map { CardScore(.tmdb, $0).caption }
            out[r.key] = [score, r.value].compactMap { $0?.nilIfBlank }.joined(separator: " · ")
        }
    }

    /// Four at a time (use-credit-imdb-ratings.ts).
    private func readScores(_ session: BrowseSession) async {
        let browsing = session.browsing, key = session.omdbKey
        var left = (page?.topPerformances.map(\.meta) ?? []).filter { imdb[$0.id] == nil }[...]
        await withTaskGroup(of: (String, Double?).self) { group in
            func next() { if let m = left.popFirst() { group.addTask { (m.id, await browsing.listedScore(m, omdbKey: key)) } } }
            for _ in 0..<4 { next() }
            for await (id, score) in group {
                if Task.isCancelled { return }
                if let score { withAnimation(Motion.quick) { imdb[id] = score } }
                next()
            }
        }
    }

    func load(_ session: BrowseSession) async {
        guard page == nil else { return }
        if state != .loading { withAnimation(Motion.quick) { state = .loading } }
        // From the app's own files, so it is there with the page and nothing moves down for it.
        async let won = session.isKid ? [] : session.extras.history.of(person: ref.name)
        do {
            guard let p = try await session.people.person(ref.number) else { withAnimation(Motion.quick) { state = .missing }; return }
            let parts = await Task.detached(priority: .userInitiated) { (Credits(p.knownFor), Credits(p.topPerformances), p.bioParts) }.value
            seen = p.completion { m in session.isWatched(TitleRef(m)) }
            var honours = await won
            if ref.name.isEmpty {
                ref.name = p.name; ref.photo = p.photo
                session.met = ref
                if !session.isKid { honours = await session.extras.history.of(person: p.name) }
            }
            withAnimation(Motion.quick) {
                page = p
                (knownFor, best, bio) = parts
                awards = honours
                arrange()
                state = .ready
            }
            async let scores: Void = readScores(session)
            async let place = session.people.place(p.id, p.department)
            async let found = try? session.people.collaborators(of: p)
            let (r, c) = await (place, found)
            withAnimation(Motion.quick) {
                rank = r
                others = (c ?? []).map { PersonRef(number: $0.id, name: $0.name, photo: $0.photo, note: [$0.role.map { Words.current.text($0.rawValue) }, tr("{n} titles together", ["n": $0.titles])].compactMap { $0 }.joined(separator: " · ")) }
            }
            await scores
        } catch is CancellationError {
        } catch { withAnimation(Motion.quick) { state = .failed((error as? BrowseFailure) ?? .unreachable) } }
    }

    private func arrange() {
        guard let page else { return }
        let f = page.filmography(sort, minRating: minRating)
        work = f.sections.map { ($0.group, Credits($0.credits)) }
        counts = (f.total, f.shown)
    }
}

/// A person's page (person.tsx): who they are over a blurred still of their work, then what they
/// are known for, who they work with, and everything they did.
struct PersonScreen: View {
    let model: AppModel
    let session: BrowseSession
    let active: Bool
    @State private var person: PersonModel
    @State private var nav = CardNav()
    @State private var wholeBio = false
    /// The award whose wins are shown.
    @State private var opened: String?
    @FocusState private var focused: Bool

    init(model: AppModel, session: BrowseSession, ref: PersonRef, active: Bool) {
        self.model = model; self.session = session; self.active = active
        _person = State(initialValue: PersonModel(ref))
    }

    var body: some View {
        UnderPage(model: model, nav: nav, active: active, focused: $focused, lines: { [person] in lines(person) }) { sizes in
            head(sizes)
            switch person.state {
            case .loading:
                VStack(alignment: .leading, spacing: 44) { ForEach(0..<2, id: \.self) { _ in RowPlaceholder(cell: sizes.poster, picture: sizes.poster * 1.5) } }.transition(.opacity)
            case .missing: PageNote(symbol: "person", title: tr("No filmography on record."), text: person.ref.name)
            case .failed(let why): FailureNote(why: why, model: model) { Task { await person.load(session) } }
            case .ready: rows(sizes).transition(.opacity)
            }
        }
        .task { await person.load(session) }
        .onAppear {
            nav.onDwell = { [person, session] id in
                let row = switch id.row {
                case "known": person.knownFor
                case "best": person.best
                default: person.work.first { $0.group.rawValue == id.row }?.credits ?? .init()
                }
                if let t = row.items.first(where: { $0.id == id.item }) { session.rested(on: t) }
            }
        }
    }

    private func lines(_ p: PersonModel) -> [CardNav.Line] {
        [.init(row: "facts", items: (p.rank == nil ? [] : ["rank"]) + p.facts.filter { $0.site != nil }.map(\.id)), .init(row: "awards", items: p.awards.map(\.id)), .init(row: "known", items: p.knownFor.items.map(\.id)), .init(row: "best", items: p.best.items.map(\.id)), .init(row: "others", items: p.others.map(\.id))]
            + p.work.map { .init(row: $0.group.rawValue, items: $0.credits.items.map(\.id)) }
    }

    // MARK: Who

    private func head(_ sizes: CardSizes) -> some View {
        let narrow = sizes.available < 900
        return HStack(alignment: .top, spacing: narrow ? 28 : 40) {
            PersonPicture(name: person.ref.name, photo: person.page?.photo ?? person.ref.photo, width: narrow ? 170 : 220, height: narrow ? 255 : 330)
                .clipShape(.rect(cornerRadius: Theme.panelRadius))
                .shadow(color: .black.opacity(0.5), radius: 24, y: 14)
                .panelMenu {
                    if let photo = person.page?.photo ?? person.ref.photo { PictureMenuItems(model: model, picture: photo, name: person.ref.name) } else { PageMenu(model: model) }
                }
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Text(person.page?.department.map(Departments.shown) ?? person.ref.note ?? " ")
                    if let r = person.rank {
                        Text("·").transition(.opacity)
                        PersonFactLink(id: CardID(row: "facts", item: "rank"), nav: nav, text: tr("Top {n}", ["n": r]), hint: tr("Open Top 100 {dept}", ["dept": person.page?.department.map(Departments.shown) ?? tr("Actors")]), bright: true, action: openRanks).transition(.opacity)
                    }
                }
                .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
                Text(person.ref.name).font(.system(size: narrow ? 38 : 48, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2).minimumScaleFactor(0.7).padding(.top, 6)
                FlowLine(spacing: 7) {
                    ForEach(person.facts) { f in
                        HStack(spacing: 7) {
                            if f.id != person.facts.first?.id { Text(verbatim: "·") }
                            if let site = f.site { PersonFactLink(id: CardID(row: "facts", item: f.id), nav: nav, text: f.text, hint: f.hint ?? "") { NSWorkspace.shared.open(site) } } else { Text(f.text) }
                        }
                    }
                }
                .font(Typeface.body).foregroundStyle(Theme.inkMuted).padding(.top, 8).frame(minHeight: 24, alignment: .top)
                .id("facts")
                if !person.awards.isEmpty { honours.padding(.top, 14).transition(.opacity) }
                if !person.bio.isEmpty { story.padding(.top, 14) }
                if person.state == .loading {
                    VStack(alignment: .leading, spacing: 12) { ForEach([520, 560, 480, 300], id: \.self) { Bar(width: narrow ? $0 * 0.7 : $0, height: 11) } }.padding(.top, 20)
                }
            }
            .frame(maxWidth: 760, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.pageInset)
        .padding(.top, 84)
        .padding(.bottom, 44)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(alignment: .top) {
            ZStack {
                if let art = person.page?.backdrop {
                    RemoteImage(art, width: 640, height: 360)
                        .frame(maxWidth: .infinity).frame(height: 560)
                        .blur(radius: 40)
                        .opacity(0.34)
                        .transition(.opacity)
                }
                LinearGradient(colors: [Theme.canvas.opacity(0.2), Theme.canvas.opacity(0.65), Theme.canvas], startPoint: .top, endPoint: .bottom)
            }
            .frame(height: 560)
            .clipped()
            .underSidebar()
        }
    }

    /// The hundred most popular of their trade.
    private func openRanks() {
        let ranks = session.ranks
        ranks.source = .tmdb; ranks.filter = PeopleFilter()
        ranks.department = person.page?.department.flatMap(PeopleDepartment.init) ?? .acting
        model.open(.people, from: nil)
    }

    /// What they won, by award (award-laurel-strip.tsx); one opens to its years.
    private var honours: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 10) {
                ForEach(person.awards) { a in
                    CardButton(id: CardID(row: "awards", item: a.id), nav: nav, press: { _ in opened = a.id }) { lit in HonourChip(award: a, lit: lit) }
                        .panelPopover(isPresented: Binding(get: { opened == a.id }, set: { if !$0 { opened = nil } })) {
                            HonourList(award: a, person: person.ref.name, open: { t in opened = nil; model.open(t) }, whole: { opened = nil; model.open(.award(a.award)) })
                                .presentationBackground(Theme.elevated)
                        }
                }
            }
            .padding(.vertical, 8)
        }
        .scrollIndicators(.never)
        .scrollClipDisabled()
        .id("awards")
    }

    /// Titles named in it that are theirs open from it.
    private var story: some View {
        var text = AttributedString()
        for (i, part) in person.bio.enumerated() {
            var s = AttributedString(part.text)
            if part.credit != nil { s.link = URL(string: "harbor-bio:\(i)"); s.foregroundColor = Theme.ink; s.font = .system(size: 15, weight: .medium) }
            text += s
        }
        let long = person.bio.reduce(0) { $0 + $1.text.count } > 420
        return VStack(alignment: .leading, spacing: 8) {
            Text(text)
                .font(Typeface.lead).lineSpacing(3)
                .foregroundStyle(Theme.ink.opacity(0.8))
                .tint(Theme.ink).textSelection(.enabled)
                .lineLimit(wholeBio ? nil : 5)
                .fixedSize(horizontal: false, vertical: true)
                .environment(\.openURL, OpenURLAction { url in
                    if let i = Int(url.absoluteString.dropFirst("harbor-bio:".count)), person.bio.indices.contains(i), let c = person.bio[i].credit { model.open(TitleRef(c.meta)) }
                    return .handled
                })
            if long {
                Button(wholeBio ? tr("Show less") : tr("Show more")) { withAnimation(Motion.quick) { wholeBio.toggle() } }
                    .buttonStyle(.plain).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.inkMuted)
            }
        }
    }

    // MARK: What they did

    @ViewBuilder private func rows(_ sizes: CardSizes) -> some View {
        VStack(alignment: .leading, spacing: 40) {
            row("known", tr("Known For"), person.knownFor, sizes, first: true)
            row("best", tr("Top Performances"), person.best, sizes, captions: person.bestWords)
            if !person.others.isEmpty {
                VStack(alignment: .leading, spacing: CardSizes.headGap) {
                    RowHeading(title: tr("Often works with"))
                    Strip(row: "others", items: person.others, nav: nav, cell: sizes.person, height: sizes.people, spacing: 20) { p, rect in
                        model.open(.person(p), from: rect.map { PageOrigin(rect: $0, art: p.photo) })
                    } card: { p, _, lit in PersonCard(name: p.name, caption: p.note, photo: p.photo, width: sizes.person, lit: lit) }
                }
                .id("others")
                .transition(.opacity)
            }
            if person.counts.total > 0 {
                filmographyHead
                if person.work.allSatisfy(\.credits.items.isEmpty) {
                    PageNote(symbol: "star", title: tr("No titles clear that rating."), text: tr("Pick a lower one to see more."))
                }
                ForEach(person.work, id: \.group) { g in
                    row(g.group.rawValue, "\(Words.current.text(g.group.title)) · \(g.credits.items.count)", g.credits, sizes)
                }
            } else if person.knownFor.items.isEmpty {
                PageNote(symbol: "film.stack", title: tr("No filmography on record."), text: tr("TMDB lists nothing for them yet."))
            }
        }
    }

    @ViewBuilder private func row(_ id: String, _ title: String, _ c: PersonModel.Credits, _ sizes: CardSizes, first: Bool = false, captions: [String: String]? = nil) -> some View {
        if !c.items.isEmpty {
            TitleRow(model: model, session: session, nav: nav, row: id, title: title, items: c.items, sizes: sizes, first: first, captions: captions ?? c.roles)
        }
    }

    private var filmographyHead: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(tr("Filmography")).font(Typeface.title).foregroundStyle(Theme.ink)
                if let s = person.seen { Text(tr("Seen {n} of {total} films", ["n": s.seen, "total": s.of])).font(Typeface.body).foregroundStyle(Theme.inkMuted) }
                HStack(spacing: 8) {
                    Text(tr("{n} of {total}", ["n": person.counts.shown, "total": person.counts.total])).monospacedDigit().contentTransition(.numericText())
                    Text(tr("Ratings count from {movie}+ votes, {tv}+ for TV", ["movie": PersonCredit.filmVotes, "tv": PersonCredit.showVotes]))
                }
                .font(Typeface.small).foregroundStyle(Theme.inkSubtle).lineLimit(1)
            }
            Spacer()
            ChoiceMenu(title: tr("Any rating"), none: tr("Any rating"), options: [6.0, 7, 7.5, 8].map { ($0, tr("Rated {r}+", ["r": $0.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: Words.current.language)))])) },
                       value: Binding(get: { person.minRating == 0 ? nil : person.minRating }, set: { v in withAnimation(Motion.quick) { person.minRating = v ?? 0 } }))
            SortMenu(options: FilmographySort.allCases.map { ($0, SortNames.shown($0.label)) },
                     value: Binding(get: { person.sort }, set: { v in withAnimation(Motion.quick) { person.sort = v } }))
        }
        .padding(.horizontal, Theme.pageInset)
        .padding(.top, 12)
        .padding(.bottom, -14)
    }
}

/// Words that lead somewhere, among others that don't.
private struct PersonFactLink: View {
    let id: CardID
    let nav: CardNav
    let text: String
    let hint: String
    var bright = false
    let action: () -> Void

    var body: some View {
        let on = nav.lit(id).on
        Button(action: action) {
            Text(text).underline(on || !bright, color: on ? Theme.ink : Theme.inkSubtle.opacity(0.6)).foregroundStyle(on || bright ? Theme.ink : Theme.inkMuted).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(hint)
        .reached(nav, id, action)
        .animation(Motion.quick, value: on)
    }
}

private struct HonourChip: View {
    let award: PersonAward
    let lit: Bool

    var body: some View {
        HStack(spacing: 10) {
            LaurelMark(award: award.award, size: 46)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 5) {
                    if award.wins > 0 { Text(award.wins == 1 ? tr("{n} win", ["n": 1]) : tr("{n} wins", ["n": award.wins])).foregroundStyle(Theme.ink) }
                    if award.nominations > 0 {
                        let n = award.nominations == 1 ? tr("{n} nom", ["n": 1]) : tr("{n} noms", ["n": award.nominations])
                        Text(award.wins > 0 ? "· " + n : n).foregroundStyle(award.wins > 0 ? Theme.inkSubtle : Theme.ink)
                    }
                }
                .font(.system(size: 12.5, weight: .semibold))
                Text(Words.current.text(award.award.label)).font(Typeface.small).foregroundStyle(Theme.inkMuted)
            }
        }
        .padding(.leading, 8).padding(.trailing, 18)
        .frame(height: 56)
        .background(Theme.elevated, in: .capsule)
        .lift(lit, width: 170)
        .fixedSize()
    }
}

private struct HonourList: View {
    let award: PersonAward
    let person: String
    let open: (TitleRef) -> Void
    let whole: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(Words.current.text(award.award.title)).font(Typeface.heading).foregroundStyle(Theme.ink)
                Spacer()
                Button(tr("View all"), action: whole).buttonStyle(PillButton())
            }
            .padding(16)
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(Array(award.entries.enumerated()), id: \.offset) { _, e in
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(verbatim: String(e.year)).monospacedDigit().foregroundStyle(Theme.inkSubtle).frame(width: 38, alignment: .leading)
                            VStack(alignment: .leading, spacing: 2) {
                                if let w = e.work, w != person {
                                    if let id = e.imdb, id.hasPrefix("tt") {
                                        Button { open(TitleRef(Meta(id: id, type: Awards.namesSeries(e.category) ? "series" : "movie", name: w, poster: "https://images.metahub.space/poster/small/\(id)/img", releaseInfo: String(e.year)))) } label: {
                                            Text(verbatim: w).fontWeight(.semibold).foregroundStyle(Theme.ink)
                                        }
                                        .buttonStyle(.plain)
                                    } else { Text(verbatim: w).fontWeight(.semibold).foregroundStyle(Theme.ink) }
                                }
                                Text(Words.current.text(e.category)).foregroundStyle(Theme.inkMuted)
                            }
                            Spacer(minLength: 12)
                            Text(e.won ? tr("Won") : tr("Nominated")).foregroundStyle(e.won ? Theme.ink : Theme.inkSubtle)
                        }
                        .font(Typeface.body)
                    }
                }
                .padding(.horizontal, 16).padding(.bottom, 16)
            }
        }
        .frame(width: 380)
        .frame(maxHeight: 420)
    }
}

enum Departments {
    static func shown(_ d: String) -> String { Words.current.text(d) }
    static let keys = [
        trKey("Acting"), trKey("Directing"), trKey("Production"), trKey("Writing"), trKey("Movies"), trKey("TV Shows"), trKey("Producing"), trKey("Cinematography"), trKey("Editing"),
        trKey("Production Design"), trKey("Costume Design"), trKey("Other Work"),
    ]
}

/// Days as the person's language writes them.
enum Days {
    static func date(_ iso: String) -> Date? {
        let p = iso.prefix(10).split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 12))
    }

    private static func format(_ template: String, _ d: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: Words.current.language)
        f.setLocalizedDateFormatFromTemplate(template)
        return f.string(from: d)
    }

    /// "3 March 1970"
    static func long(_ iso: String) -> String? { date(iso).map { format("dMMMMy", $0) } }
    /// "Tuesday 3 March"
    static func weekday(_ iso: String) -> String? { date(iso).map { format("EEEEdMMMM", $0) } }
    static func month(_ year: Int, _ month: Int) -> String { date("\(year)-\(month)-1").map { format("LLLLy", $0) } ?? "" }
    static func time(_ ms: Int) -> String {
        Date(timeIntervalSince1970: Double(ms) / 1000).formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: Locale(identifier: Words.current.language)))
    }
    /// "Mon" … as a week starts here.
    static func weekdays(mondayFirst: Bool) -> [String] {
        let f = DateFormatter()
        f.locale = Locale(identifier: Words.current.language)
        let all = f.shortStandaloneWeekdaySymbols ?? []
        return mondayFirst && all.count == 7 ? Array(all[1...]) + [all[0]] : all
    }
}
