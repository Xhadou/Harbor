import HarborKit
import SwiftUI

/// All of a cinema or of ten years, or the films and shows of each prize.
struct KindPage: View {
    let list: KindList
    @Environment(AppModel.self) private var app

    var body: some View {
        if let b = app.browse {
            let held = app.heldTitles
            Group { if list == .awards { PrizeShelves(session: b, held: held) } else { KindGrid(session: b, held: held, list: list) } }.id(HeldPage(b, held))
        } else { WaitingPage() }
    }
}

private struct KindGrid: View {
    let session: BrowseSession
    let held: Set<Place>
    let list: KindList
    @State private var state = FilterState()
    @State private var asks = false
    @State private var narrowed: Narrowed?

    private var offer: FilterOffer {
        FilterOffer(kinds: list.kinds(held), genres: FilterOffer.genres(list.kinds(held)), years: list.filter != nil, services: session.browsing.services)
    }

    var body: some View {
        GridScroll(title: list.name, large: true) { GridView(id: "grid", grid: narrowed.flatMap { $0.waits ? nil : $0.grid }) }
            .filters($state, offer, $asks)
            .onChange(of: state, initial: true) {
                if narrowed == nil {
                    let browsing = session.browsing(held), list = list, held = held
                    narrowed = Narrowed { s in GridModel(browsing.grid(list.wish(s, held), of: list.filter)) }
                }
                narrowed?.follow(state, always: true)
            }
    }
}

extension KindList {
    /// What is asked for: ten years stay the page's own, whatever else it is narrowed to.
    func wish(_ s: FilterState, _ held: Set<Place> = []) -> TitleWish {
        var w = s.wish(kinds(held))
        if case .decade(let y) = self { w.decade = y }
        return w
    }
}

/// Each prize with the titles that won it or were up for it.
private struct PrizeShelves: View {
    let session: BrowseSession
    let held: Set<Place>
    @State private var prizes: Prizes?
    @State private var tries = 0

    var body: some View {
        let state = prizes?.state ?? .loading, shelves = prizes?.shelves ?? []
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.rows) {
                if shelves.isEmpty, state == .loading { ForEach(0..<4, id: \.self) { _ in ShelfWaiting(title: nil) } }
                ForEach(shelves) { p in
                    TitleShelf(id: "award-\(p.id)", title: Words.current.text(p.award.name), items: p.films, more: { Way.shared.open(.award(p.award), from: nil) })
                }
            }
            .padding(.top, 8).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden).background(Theme.canvas).navigationTitle(KindList.awards.name).navigationBarTitleDisplayMode(.large)
        .overlay {
            switch state {
            case .loading, .ready: EmptyView()
            case .empty: Nothing(symbol: "film.stack", title: tr("Nothing here yet."))
            case .failed: Failed(why: .unreachable) { tries += 1 }
            }
        }
        .task(id: tries) {
            if prizes == nil {
                let lists = session.extras.lists, history = session.extras.history
                prizes = Prizes(HeldCheck(held, session.browsing), awards: { await lists.awards() }, films: { await history.summary($0).films.map(TitleRef.init) })
            }
            await prizes?.load()
        }
    }
}

/// The prizes one after the other, each with the first of its titles that aren't held. Left before all are in, it goes on
/// where it was.
@MainActor
@Observable
final class Prizes {
    struct Shelf: Identifiable { let award: Award, films: [TitleRef]; var id: String { award.id } }
    enum State { case loading, ready, empty, failed }

    private(set) var shelves: [Shelf] = []
    private(set) var state = State.loading
    static let most = 20
    @ObservationIgnored private let check: HeldCheck
    @ObservationIgnored private let awards: () async -> [Award]
    @ObservationIgnored private let films: (Award) async -> [TitleRef]
    @ObservationIgnored private var asked: Set<String> = []

    init(_ check: HeldCheck, awards: @escaping () async -> [Award], films: @escaping (Award) async -> [TitleRef]) { self.check = check; self.awards = awards; self.films = films }

    func load() async {
        guard state != .ready else { return }
        state = .loading
        var failed = false
        let all = await awards().filter { !$0.isAnime }
        for a in all where !asked.contains(a.id) {
            do {
                let open = try await check.first(Self.most, of: await films(a))
                guard !Task.isCancelled, !asked.contains(a.id) else { return }
                asked.insert(a.id)
                if !open.isEmpty { withAnimation(Motion.quick) { shelves.append(Shelf(award: a, films: open)) } }
            } catch {
                guard !Task.isCancelled else { return }
                failed = true
            }
        }
        guard !Task.isCancelled else { return }
        state = failed || all.isEmpty ? (shelves.isEmpty ? .failed : .loading) : shelves.isEmpty ? .empty : .ready
    }
}
