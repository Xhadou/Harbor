import HarborKit
import SwiftUI

/// A prize: the films that won it and the people who won most, or everyone year by year.
struct AwardPage: View {
    let award: Award
    @Environment(AppModel.self) private var app

    var body: some View {
        if let b = app.browse { Prize(award: award, session: b, held: app.heldTitles).id(HeldPage(b, app.heldTitles)) } else { WaitingPage() }
    }
}

private struct Prize: View {
    let award: Award
    let session: BrowseSession
    /// Titles a PIN holds are in neither of its lists.
    let held: Set<Place>
    private enum Tab: Hashable { case gallery, list }
    @Environment(AppModel.self) private var app
    @Environment(\.pageWidth) private var page
    @State private var tab = Tab.gallery
    @State private var sifted: Sifted<TitleRef>?
    @State private var lists: Sifted<AwardHistory>?
    @State private var people: [AwardWinner] = []
    @State private var found = Honoured()
    @State private var whole = false
    @State private var decade: String?
    @State private var asks = false

    private static let roles: [AwardWinner.Role] = [.actor, .director, .writer]
    private var films: [TitleRef] { sifted?.shown ?? [] }
    private var history: [AwardHistory] { lists?.shown ?? [] }
    private var few: Int { CardSize.across(page) * 4 }
    private var decades: [Int] { Set(history.flatMap(\.winners).map { $0.year / 10 * 10 }).sorted(by: >) }

    var body: some View {
        // An anime ceremony's winners are names alone, without posters to show.
        let tab = award.isAnime ? .list : tab
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.rows) {
                PageHead(of: films.first, kicker: award.isAnime ? tr("Anime award") : award.shorthand, title: Words.current.text(award.title), text: Words.current.text(award.sub),
                         facts: tr("Founded {year}", ["year": String(award.founded)]))
                if !award.isAnime {
                    Picker(tr("Gallery"), selection: $tab) { Text(tr("Gallery")).tag(Tab.gallery); Text(tr("Full list")).tag(Tab.list) }
                        .pickerStyle(.segmented).padding(.horizontal, Theme.inset).padding(.top, -8)
                }
                switch tab {
                case .gallery: gallery
                case .list: list
                }
            }
            .padding(.bottom, 40)
        }
        .ignoresSafeArea(edges: .top).background(Theme.canvas).bareTop(until: 200)
        .navigationTitle(Words.current.text(award.title)).navigationBarTitleDisplayMode(.inline).toolbar(removing: .title)
        .toolbar { if tab == .list, decades.count > 1 { ToolbarItem(placement: .topBarTrailing) { FilterButton(on: decade != nil) { asks = true } } } }
        .sheet(isPresented: $asks) {
            FilterSheet(parts: [FilterPart(title: tr("Decade"), none: tr("All years"), choices: decades.map { .init(value: String($0), words: decadeShown($0)) }, chosen: $decade)], clear: decade == nil ? nil : { decade = nil })
        }
        .animation(Motion.quick, value: tab).animation(Motion.quick, value: decade)
        .task { await load() }
        .onChange(of: tab) { goOn() }
        .onDisappear { sifted?.stop(); lists?.stop() }
    }

    private func load() async {
        let awards = session.extras.history, check = HeldCheck(held, session.browsing)
        if sifted == nil {
            let all = await awards.summary(award), titles = all.films.map(TitleRef.init)
            // Where nothing has to be asked it is all there at once.
            let size = check.asks ? 20 : max(1, titles.count)
            let next = Sifted(stride(from: 0, to: titles.count, by: size).map { Array(titles[$0..<min($0 + size, titles.count)]) }) { try await check.open($0) }
            withAnimation(Motion.quick) { sifted = next; people = all.people }
        }
        if lists == nil {
            let award = award
            lists = Sifted(await awards.history(award).filter { !$0.winners.isEmpty }.map { [$0] }) { g in try await g.first?.open(award, check).map { [$0] } ?? [] }
        }
        guard !Task.isCancelled else { return }
        goOn()
        guard session.hasKey else { return }
        let browsing = session.browsing
        await found.learn(people) { try await browsing.person(named: $0.name, role: $0.role) }
    }

    /// What is to be seen of the open one of the two.
    private func goOn() {
        sifted?.more(until: whole ? films.count + 1 : few + 1)
        if award.isAnime || tab == .list { lists?.more(until: .max) }
    }

    /// None but held ones, or none on record.
    private func nothing(held: Bool) -> some View { held ? Nothing(symbol: "lock", title: tr("Locked by this profile's PIN")) : Nothing(symbol: "laurel.leading", title: tr("No winners are catalogued for this award yet.")) }

    @ViewBuilder private var gallery: some View {
        let done = sifted?.done ?? false, stuck = sifted?.stuck ?? false
        if done, films.isEmpty { nothing(held: sifted?.holdsAll == true) } else {
            VStack(alignment: .leading, spacing: 12) {
                ShelfHead(title: tr("Winning films & shows"), more: whole || done && films.count <= few ? nil : { showAll() })
                TitleWall(id: "films", items: whole ? films : Array(films.prefix(few)), going: whole ? !done : !done && films.count < few, stuck: stuck, goesOn: { if whole || stuck { goOn() } })
                if !whole, films.count > few {
                    Button(done ? tr("View all {n} winners", ["n": films.count]) : tr("View all")) { showAll() }.buttonStyle(.glass).controlSize(.large).frame(maxWidth: .infinity).padding(.top, 8)
                }
            }
            ForEach(Self.roles, id: \.self) { role in
                let faces = faces(role)
                if !faces.isEmpty { Shelf(Self.name(role), items: faces) { FaceTile(person: $0, row: role.rawValue) } }
            }
        }
    }

    private func showAll() {
        withAnimation(Motion.open) { whole = true }
        goOn()
    }

    private static func name(_ r: AwardWinner.Role) -> String { switch r { case .actor: tr("Celebrated actors"); case .director: tr("Acclaimed directors"); case .writer: tr("Honored writers") } }

    private func faces(_ role: AwardWinner.Role) -> [PersonRef] {
        var seen = Set<Int>()
        return people.filter { $0.role == role }.compactMap { w in
            guard let hit = found.known[Honoured.key(w)], seen.insert(hit.id).inserted else { return nil }
            return PersonRef(number: hit.id, name: hit.name, photo: hit.photo, note: w.wins > 1 ? tr("{n} wins", ["n": w.wins]) : held.isEmpty ? w.work : nil)
        }
    }

    // MARK: Year by year

    @ViewBuilder private var list: some View {
        let groups = AwardHistory.filtered(history, decade: decade.flatMap(Int.init), text: "")
        if groups.isEmpty, lists?.done == true { nothing(held: lists?.holdsAll == true) }
        ForEach(groups) { g in
            VStack(alignment: .leading, spacing: 0) {
                ShelfHead(title: Words.current.text(g.category.name)).padding(.bottom, 6)
                LazyVStack(alignment: .leading, spacing: 0) { ForEach(g.winners) { winner($0, in: g) } }
            }
        }
        if lists?.stuck == true { Missing(words: tr("Couldn't load more.")) { goOn() } } else if lists?.done != true { ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24) }
    }

    private func winner(_ w: AwardHistory.Winner, in g: AwardHistory) -> some View {
        let title = w.title(in: g, of: award), others = w.recipients.filter { $0 != w.work }
        let line = HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(verbatim: String(w.year)).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.inkSubtle)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: w.work).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                if !others.isEmpty { Text(verbatim: others.joined(separator: ", ")).font(.footnote).foregroundStyle(Theme.inkMuted) }
            }
            Spacer(minLength: 0)
            if title != nil { Image(systemName: "chevron.forward").font(.footnote.bold()).foregroundStyle(Theme.inkSubtle) }
        }
        .multilineTextAlignment(.leading).padding(.horizontal, Theme.inset).padding(.vertical, 8).frame(minHeight: 44).contentShape(.rect)
        return Group {
            if let title {
                Button { app.open(title) } label: { line }.buttonStyle(.plain)
            } else { line }
        }
    }
}

extension AwardHistory.Winner {
    /// The title it went to, where it has a page.
    func title(in g: AwardHistory, of award: Award) -> TitleRef? {
        guard let imdb, ["tt", "kitsu:", "anilist:"].contains(where: imdb.hasPrefix) else { return nil }
        return TitleRef(id: imdb, type: g.type(of: award), name: work, releaseInfo: String(year))
    }
}

extension AwardHistory {
    /// All of a category's titles are of one kind.
    fileprivate func type(of award: Award) -> String { (award.isAnime ? !isFilm : isSeries) ? "series" : "movie" }

    /// It without the winners that are held; nil where none is left. One known by its name alone can't be asked about,
    /// and isn't shown while Anime is held.
    @MainActor func open(_ award: Award, _ check: HeldCheck) async throws -> AwardHistory? {
        if award.isAnime && check.held.contains(.anime) || TitleRef(id: "", type: type(of: award), name: "").held(by: check.held) { return nil }
        guard check.asks else { return self }
        let open = Set(try await check.open(winners.compactMap { $0.title(in: self, of: award) }).map(\.id))
        var g = self
        g.winners = winners.filter { $0.imdb.map(open.contains) == true }
        return g.winners.isEmpty ? nil : g
    }
}

/// The people a prize went to, as TMDB knows them: a few at a time, in the order they are shown. A visit that was
/// cut short is gone on with at the next.
@MainActor
@Observable
final class Honoured {
    private(set) var known: [String: PersonHit] = [:]
    @ObservationIgnored private var answered: Set<String> = []

    nonisolated static func key(_ w: AwardWinner) -> String { "\(w.role.rawValue)\(w.name)" }

    func learn(_ people: [AwardWinner], _ ask: @escaping @Sendable (AwardWinner) async throws -> PersonHit?) async {
        let rest = people.filter { !answered.contains(Self.key($0)) }
        for start in stride(from: 0, to: rest.count, by: 8) {
            let hits = await withTaskGroup(of: (String, PersonHit??).self) { group in
                for w in rest[start..<min(start + 8, rest.count)] { group.addTask { (Self.key(w), try? .some(await ask(w))) } }
                var out: [String: PersonHit?] = [:]
                for await (key, answer) in group { if let answer { out.updateValue(answer, forKey: key) } }
                return out
            }
            guard !Task.isCancelled else { return }
            answered.formUnion(hits.keys)
            withAnimation(Motion.quick) { known.merge(hits.compactMapValues { $0 }) { $1 } }
        }
    }
}
