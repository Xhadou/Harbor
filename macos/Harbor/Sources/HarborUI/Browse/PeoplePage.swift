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
        } catch is CancellationError { asked = "" } catch {
            guard asked == key else { return }
            withAnimation(Motion.quick) { list = []; state = .failed((error as? BrowseFailure) ?? .unreachable) }
        }
    }
}

/// Everyone, by the week's places: the first of them large, then the rest in a list with what
/// they are known for (people.tsx).
struct PeopleScreen: View {
    let model: AppModel
    let session: BrowseSession
    @Bindable var people: PeopleModel
    let active: Bool
    @State private var nav = CardNav()
    @FocusState private var focused: Bool
    @FocusState private var searching: Bool

    init(model: AppModel, session: BrowseSession, active: Bool) {
        self.model = model; self.session = session; self.active = active
        people = session.ranks
    }

    var body: some View {
        UnderPage(model: model, nav: nav, active: active && !searching, focused: $focused,
                  lines: { [people] in [.init(row: "people", items: people.shown.map { "\($0.id)" }, columns: 1)] }) { sizes in
            PageHeading(title: tr("Top People"), note: Words.current.text(people.source.about), under: true)
            controls.padding(.top, 22).padding(.bottom, 26)
            content(sizes)
        }
        .task(id: "\(people.source)|\(people.department)") { await people.load() }
    }

    private var controls: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                if people.sources.count > 1 { PillPicker(people.sources.map { ($0, Words.current.text($0.label)) }, value: $people.source) }
                PillPicker(PeopleDepartment.allCases.map { ($0, Words.current.text($0.label)) }, value: $people.department)
            }
            HStack(spacing: 10) {
                PageSearchField(prompt: tr("Search people"), text: $people.filter.text, focus: $searching).frame(width: 240)
                ChoiceMenu(title: tr("Genre"), none: tr("Any genre"), options: PeopleFilter.genres.map { ($0, GenreNames.shown($0)) }, value: $people.filter.genre)
                if !people.countries.isEmpty {
                    ChoiceMenu(title: tr("Country"), none: tr("Any country"), options: people.countries.map { ($0.id, TileList.countryName($0.id, $0.name)) }, value: $people.filter.country)
                }
            }
        }
        .padding(.horizontal, Theme.pageInset)
        .animation(Motion.quick, value: people.sources)
    }

    @ViewBuilder private func content(_ sizes: CardSizes) -> some View {
        switch people.state {
        case .loading:
            VStack(spacing: 6) { ForEach(0..<9, id: \.self) { _ in PersonRowBones() } }.padding(.horizontal, Theme.pageInset).transition(.opacity)
        case .failed(let why):
            FailureNote(why: why, model: model) { Task { await people.load(again: true) } }
        case .ready:
            let list = people.shown
            if list.isEmpty {
                PageNote(symbol: "person.2", title: tr("Nobody matches"), text: tr("Try another name, genre or country."))
            } else {
                LazyVStack(alignment: .leading, spacing: 6) {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, p in
                        if i == 0 || PeopleBand(rank: list[i - 1].rank) != PeopleBand(rank: p.rank) {
                            Text(PeopleNames.band(PeopleBand(rank: p.rank)))
                                .font(Typeface.heading).foregroundStyle(Theme.ink)
                                .padding(.top, i == 0 ? 0 : 30).padding(.bottom, 8).padding(.leading, 0)
                        }
                        CardButton(id: CardID(row: "people", item: "\(p.id)"), nav: nav, press: { rect in
                            model.open(.person(PersonRef(p)), from: rect.map { PageOrigin(rect: PersonRow.photo(in: $0, first: p.rank == 1), art: p.photo, aspect: 1, round: true) })
                        }) { lit in PersonRow(person: p, lit: lit) }
                    }
                }
                .padding(.horizontal, Theme.pageInset)
                .id("people")
                .transition(.opacity)
            }
        }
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
    let person: RankedPerson
    let lit: Bool
    @Environment(\.windowWidth) private var windowWidth

    private static let numeral: CGFloat = 76
    private static func size(_ first: Bool) -> CGFloat { first ? 116 : 72 }

    /// Where the face is in the row, for the page to grow out of.
    static func photo(in row: CGRect, first: Bool) -> CGRect {
        let s = size(first)
        let left = Words.current.language == "ar" ? row.maxX - 14 - numeral - s : row.minX + 14 + numeral
        return CGRect(x: left, y: row.midY - s / 2, width: s, height: s)
    }

    var body: some View {
        let first = person.rank == 1, size = Self.size(first)
        HStack(spacing: 0) {
            Text(verbatim: "\(person.rank)")
                .font(.system(size: first ? 44 : person.rank > 99 ? 22 : 28, weight: .bold, design: .rounded))
                .foregroundStyle(person.rank <= 3 ? Theme.ink : Theme.inkSubtle)
                .monospacedDigit()
                .frame(width: Self.numeral, alignment: .leading)
            PersonPicture(name: person.name, photo: person.photo, width: size, height: size)
                .clipShape(.circle)
                .lift(lit, width: size * 2)
            VStack(alignment: .leading, spacing: 4) {
                Text(person.name).font(.system(size: first ? 24 : 16, weight: .semibold)).foregroundStyle(Theme.ink)
                HStack(spacing: 6) {
                    Text(Words.current.text(person.department.one))
                    movement
                }
                .font(Typeface.body).foregroundStyle(Theme.inkMuted)
                if first { Text(person.knownFor.prefix(3).map(\.name).joined(separator: " · ")).font(Typeface.body).foregroundStyle(Theme.inkSubtle) }
            }
            .lineLimit(1)
            .padding(.leading, 20)
            Spacer(minLength: 16)
            HStack(spacing: 8) {
                ForEach(Array(person.knownFor.prefix(windowWidth < 1100 ? 3 : 5).enumerated()), id: \.offset) { _, m in
                    let w: CGFloat = first ? 74 : 46
                    CardPicture(m.poster, width: w, height: w * 1.5)
                        .frame(width: w, height: w * 1.5)
                        .background(Theme.elevated)
                        .clipShape(.rect(cornerRadius: 6))
                        .help(m.name)
                }
            }
        }
        .padding(.horizontal, 14)
        .frame(height: first ? 148 : 92)
        .background(RoundedRectangle(cornerRadius: Theme.panelRadius).fill(Theme.raised.opacity(lit ? 0.6 : first ? 0.32 : 0)))
        .animation(lit ? Motion.liftIn : Motion.liftOut, value: lit)
        .contentShape(Rectangle())
    }

    @ViewBuilder private var movement: some View {
        switch person.movement {
        case .new: Text("·"); Text(tr("New to the chart")).foregroundStyle(Theme.ink)
        case .moved(let n) where n != 0:
            Text("·")
            HStack(spacing: 2) {
                Image(systemName: n > 0 ? "arrow.up" : "arrow.down").font(.system(size: 9, weight: .bold))
                Text(verbatim: "\(abs(n))").monospacedDigit()
            }
            .help(n > 0 ? tr("Up {n} spots this week", ["n": n]) : tr("Down {n} this week", ["n": -n]))
        default: EmptyView()
        }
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
