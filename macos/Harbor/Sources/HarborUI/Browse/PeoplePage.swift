import HarborKit
import Observation
import SwiftUI

/// A person as a card knows them.
public struct PersonRef: Hashable, Sendable, Identifiable {
    public var number: Int
    public var name: String
    public var photo: String?
    /// What they are known for, or the part they play.
    var note: String?
    public var id: String { "p\(number)" }

    init(number: Int, name: String, photo: String?, note: String? = nil) { self.number = number; self.name = name; self.photo = photo; self.note = note }

    init(_ p: RankedPerson) { self.init(number: p.id, name: p.name, photo: p.photo, note: Words.current.text(p.department.one)) }
}

/// The lists of people, as the People page and Discover's row show them.
@MainActor
@Observable
final class PeopleModel {
    enum State: Equatable { case loading, ready, failed(BrowseFailure) }

    private(set) var state = State.loading
    private(set) var list: [RankedPerson] = []
    private(set) var sources: [PeopleSource] = []
    private(set) var countries: [PeopleManifest.Country] = []
    var source = PeopleSource.trending
    var department = PeopleDepartment.acting
    var filter = PeopleFilter()
    /// The first of the week's list, for Discover.
    private(set) var front: [PersonRef] = []
    @ObservationIgnored private unowned let session: BrowseSession
    @ObservationIgnored private var asked = ""

    init(_ session: BrowseSession) { self.session = session }

    var shown: [RankedPerson] { filter(list) }

    /// Pictures from the first one's work, by whose they are.
    private(set) var stills: [Int: [String]] = [:]
    /// What each of the list won a prize for, by the work's plain name.
    private var prizes: [String: [String: Award]] = [:]

    /// The prize each of their best known titles won them.
    func won(by p: RankedPerson) -> [String: Award] {
        guard let mine = prizes[p.name] else { return [:] }
        return Dictionary(p.knownFor.compactMap { m in mine[Awards.key(m.name)].map { (m.id, $0) } }) { a, _ in a }
    }

    /// From their own page, which is there at once when it is opened.
    func readStills(_ p: RankedPerson) async {
        guard stills[p.id] == nil, let page = try? await session.people.person(p.id) else { return }
        withAnimation(.easeInOut(duration: 0.8)) { stills[p.id] = page.stills }
    }

    private func readPrizes() async {
        let names = list.map(\.name).filter { prizes[$0] == nil }
        guard !names.isEmpty else { return }
        let won = await session.extras.history.won(by: names)
        withAnimation(Motion.quick) { for n in names { prizes[n] = won[n] ?? [:] } }
    }

    func loadFront() async {
        guard front.isEmpty, let l = try? await session.people.list(.trending, .acting) else { return }
        withAnimation(Motion.quick) { front = l.people.prefix(20).map(PersonRef.init) }
    }

    func load(again: Bool = false) async {
        if sources.isEmpty {
            async let s = session.people.sources()
            async let c = session.people.countries()
            (sources, countries) = await (s, c)
            if !sources.contains(source), let first = sources.first { source = first }
        }
        let key = "\(source)|\(department)"
        guard again || key != asked else { return }
        asked = key
        withAnimation(Motion.quick) { state = .loading }
        do {
            let l = try await session.people.list(source, department)
            guard asked == key else { return }
            withAnimation(Motion.quick) { list = l.people; state = .ready }
            await readPrizes()
        } catch is CancellationError { asked = "" } catch {
            guard asked == key else { return }
            withAnimation(Motion.quick) { list = []; state = .failed((error as? BrowseFailure) ?? .unreachable) }
        }
    }
}

/// Everyone, by the week's places: the first of them large over their work, then the rest in a
/// list with what they are known for (people.tsx). What narrows it stays at the window's foot.
struct PeopleScreen: View {
    let model: AppModel
    let session: BrowseSession
    @Bindable var people: PeopleModel
    let active: Bool
    @State private var nav = CardNav()
    @State private var peek = KnownPeek()
    @FocusState private var focused: Bool
    @FocusState private var searching: Bool
    @Environment(\.windowWidth) private var windowWidth

    init(model: AppModel, session: BrowseSession, active: Bool) {
        self.model = model; self.session = session; self.active = active
        people = session.ranks
    }

    /// Whoever leads the list, while nobody is looked for by name.
    private var first: RankedPerson? {
        guard people.state == .ready, people.filter.text.nilIfBlank == nil, let p = people.shown.first, p.photo != nil || !p.knownFor.isEmpty else { return nil }
        return p
    }

    var body: some View {
        let first = first, list = people.shown.filter { $0.id != first?.id }
        UnderPage(model: model, nav: nav, active: active && !searching, focused: $focused, lines: { lines(first, list) }) { sizes in
            if let first {
                PeopleHero(model: model, nav: nav, person: first, source: people.source, stills: people.stills[first.id] ?? [], prizes: people.won(by: first), peek: peek, active: active)
                    .id(first.id).transition(.opacity)
                    .task(id: first.id) { await people.readStills(first) }
            } else {
                PageHeading(title: tr("Top People"), under: true).transition(.opacity)
            }
            lists(PeopleBand.present(list)).padding(.top, first == nil ? 22 : 6).padding(.bottom, 26)
            content(list, alone: first != nil)
            Color.clear.frame(height: 56)
        }
        .onScrollPhaseChange { _, now in if now != .idle, !nav.justKeyed { peek.close() } }
        .overlay(alignment: .bottom) { bar }
        .overlay { KnownPeekLayer(peek: peek) }
        .onChange(of: model.pages.count) { peek.close() }
        .onChange(of: people.filter) { peek.close() }
        .onChange(of: [people.source.rawValue, people.department.rawValue, people.filter.genre ?? "", people.filter.country ?? ""]) { peek.close(); nav.jump(to: "top", top: true) }
        .task(id: "\(people.source)|\(people.department)") { await people.load() }
    }

    private func lines(_ first: RankedPerson?, _ list: [RankedPerson]) -> [CardNav.Line] {
        var out: [CardNav.Line] = []
        if let first {
            out.append(.init(row: PeopleHero.worksRow, items: PeopleHero.works(first).indices.map(KnownStrip.item)))
            out.append(.init(row: PeopleHero.row, items: ["view"]))
        }
        out.append(.init(row: "bands", items: jumps ? PeopleBand.present(list).map(\.band.rawValue) : []))
        out += list.map { p in .init(row: PersonRow.row(p), items: [PersonRow.whole] + p.knownFor.prefix(works).indices.map(KnownStrip.item)) }
        // As a grid of one line each, so the page brings the row to its middle, clear of the bar at the foot.
        return out.map { .init(row: $0.row, items: $0.items, columns: max($0.items.count, 1)) }
    }

    private var works: Int { windowWidth < 1100 ? 3 : 5 }
    private var jumps: Bool { windowWidth >= 768 }

    /// Which list, and the way to a part of it.
    private func lists(_ bands: [(band: PeopleBand, first: Int)]) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if people.sources.count > 1 { PillPicker(people.sources.map { ($0, Words.current.text($0.label)) }, value: $people.source) }
                Spacer(minLength: 0)
                if jumps {
                    HStack(spacing: 2) {
                        ForEach(bands, id: \.band) { b in
                            let go = { nav.jump(to: b.first) }
                            JumpButton(text: PeopleNames.band(b.band), action: go).reached(nav, CardID(row: "bands", item: b.band.rawValue), go)
                        }
                    }
                    .id("bands")
                    .transition(.opacity)
                }
            }
            Text(Words.current.text(people.source.about)).font(Typeface.body).foregroundStyle(Theme.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, Theme.pageInset)
        .animation(Motion.quick, value: people.sources)
    }

    private var bar: some View {
        VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { trades; Spacer(minLength: 12); choices; search }
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) { trades; Spacer(minLength: 0) }
                    HStack(spacing: 10) { choices; Spacer(minLength: 0); search }
                }
            }
            if !people.filter.isEmpty, people.state == .ready {
                Text(tr("{n} of {total}", ["n": people.shown.count, "total": people.list.count])).font(Typeface.small).monospacedDigit().foregroundStyle(Theme.inkMuted)
                    .contentTransition(.numericText()).padding(.leading, 14).transition(.opacity)
            }
        }
        .padding(10)
        .glassEffect(.regular, in: .rect(cornerRadius: 27))
        .padding(.horizontal, Theme.pageInset - 10)
        .padding(.bottom, 14)
        .animation(Motion.quick, value: people.filter)
    }

    private var trades: some View { PillPicker(PeopleDepartment.allCases.map { ($0, Words.current.text($0.label)) }, value: $people.department) }

    @ViewBuilder private var choices: some View {
        ChoiceMenu(title: tr("Genre"), none: tr("Any genre"), options: PeopleFilter.genres.map { ($0, GenreNames.shown($0)) }, value: $people.filter.genre)
        if !people.countries.isEmpty {
            ChoiceMenu(title: tr("Country"), none: tr("Any country"), options: people.countries.map { ($0.id, TileList.countryName($0.id, $0.name)) }, value: $people.filter.country)
                .help(tr("Birthplace, not nationality"))
        }
    }

    private var search: some View { PageSearchField(prompt: tr("Search people"), text: $people.filter.text, focus: $searching).frame(width: 190) }

    @ViewBuilder private func content(_ list: [RankedPerson], alone: Bool) -> some View {
        switch people.state {
        case .loading:
            VStack(spacing: 6) { ForEach(0..<9, id: \.self) { _ in PersonRowBones() } }.padding(.horizontal, Theme.pageInset).transition(.opacity)
        case .failed(let why):
            FailureNote(why: why, model: model) { Task { await people.load(again: true) } }
        case .ready:
            if list.isEmpty {
                if !alone {
                    PageNote(symbol: "person.2", title: tr("No people match these filters"), text: tr("Widen the department or country to see more."),
                             action: (tr("Clear filters"), { withAnimation(Motion.quick) { people.filter = PeopleFilter() } }))
                }
            } else {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, p in
                        VStack(alignment: .leading, spacing: 0) {
                            if i == 0 || PeopleBand(rank: list[i - 1].rank) != PeopleBand(rank: p.rank) {
                                Text(PeopleNames.band(PeopleBand(rank: p.rank)))
                                    .font(Typeface.heading).foregroundStyle(Theme.ink)
                                    .padding(.top, i == 0 ? 0 : 30).padding(.bottom, 14)
                            }
                            PersonRow(model: model, nav: nav, person: p, works: works, prizes: people.won(by: p), peek: peek)
                        }
                    }
                }
                .padding(.horizontal, Theme.pageInset)
                .transition(.opacity)
            }
        }
    }
}

/// A way to a part of the page, quiet among what stands beside it.
private struct JumpButton: View {
    let text: String
    let action: () -> Void
    @State private var over = false
    @Environment(\.keyLit) private var lit

    var body: some View {
        Button(action: action) {
            Text(text).font(.system(size: 12.5, weight: .medium)).monospacedDigit().foregroundStyle(over || lit ? Theme.ink : Theme.inkSubtle)
                .padding(.horizontal, 10).frame(height: 28).background(over || lit ? Theme.fillWell : .clear, in: .capsule).contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
        .animation(Motion.quick, value: over || lit)
    }
}

enum PeopleNames {
    static func band(_ b: PeopleBand) -> String { b == .ten ? tr("Top 10") : b.rawValue }
    static let keys = [
        trKey("Trending"), trKey("Top on TMDB"), trKey("Consensus"), trKey("Actor"), trKey("Actors"), trKey("Director"), trKey("Directors"), trKey("Producer"), trKey("Producers"),
        trKey("Writer"), trKey("Writers"), trKey("People from the week's hottest titles, weighted by what is being talked about."), trKey("Steady popularity across TMDB right now."),
        trKey("A blend of the sources above by percentile. Degrades gracefully when one is missing."),
    ]
}

/// One place in the list: the number, the face, the name, and what they are known for.
private struct PersonRow: View {
    let model: AppModel
    let nav: CardNav
    let person: RankedPerson
    let works: Int
    let prizes: [String: Award]
    let peek: KnownPeek

    static let whole = "person"
    static func row(_ p: RankedPerson) -> String { "person\(p.id)" }
    private static let numeral: CGFloat = 76, size: CGFloat = 72

    /// Where the face is in the row, for the page to grow out of.
    private static func photo(in row: CGRect) -> CGRect {
        CGRect(x: Words.current.language == "ar" ? row.maxX - numeral - size : row.minX + numeral, y: row.midY - size / 2, width: size, height: size)
    }

    var body: some View {
        let row = Self.row(person), titles = person.knownFor.prefix(works).map(TitleRef.init)
        let on = nav.lit(CardID(row: row, item: Self.whole)).on || titles.indices.contains { nav.lit(CardID(row: row, item: KnownStrip.item($0))).on }
        HStack(spacing: 16) {
            CardButton(id: CardID(row: row, item: Self.whole), nav: nav, press: { rect in
                model.open(.person(PersonRef(person)), from: rect.map { PageOrigin(rect: Self.photo(in: $0), art: person.photo, aspect: 1, round: true) })
            }) { who(lit: $0) }
            KnownStrip(model: model, nav: nav, row: row, titles: titles, prizes: prizes, width: 46, peek: peek)
        }
        .padding(.horizontal, 14)
        .frame(height: 92)
        .background(RoundedRectangle(cornerRadius: Theme.panelRadius).fill(Theme.raised.opacity(on ? 0.6 : 0)))
        .animation(on ? Motion.liftIn : Motion.liftOut, value: on)
        .id(row)
    }

    private func who(lit: Bool) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: "\(person.rank)")
                .font(.system(size: person.rank > 99 ? 22 : 28, weight: .bold, design: .rounded))
                .foregroundStyle(person.rank <= 3 ? Theme.ink : Theme.inkSubtle)
                .monospacedDigit()
                .frame(width: Self.numeral, alignment: .leading)
            PersonPicture(name: person.name, photo: person.photo, width: Self.size, height: Self.size)
                .clipShape(.circle)
                .lift(lit, width: Self.size * 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(person.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                HStack(spacing: 6) {
                    Text(Words.current.text(person.department.one))
                    PersonMovement(movement: person.movement)
                }
                .font(Typeface.body).foregroundStyle(Theme.inkMuted)
            }
            .lineLimit(1)
            .padding(.leading, 20)
            Spacer(minLength: 0)
        }
        .frame(height: 92)
        .contentShape(Rectangle())
    }
}

private struct PersonRowBones: View {
    var body: some View {
        HStack(spacing: 20) {
            Bar(width: 26, height: 18).frame(width: 56, alignment: .leading)
            Circle().fill(Theme.elevated.opacity(0.6)).frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: 10) { Bar(width: 170, height: 13); Bar(width: 80, height: 10) }
            Spacer()
        }
        .padding(.horizontal, 14)
        .frame(height: 92)
    }
}
