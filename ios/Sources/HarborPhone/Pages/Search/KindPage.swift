import HarborKit
import SwiftUI

/// All of a cinema or of ten years, or the films and shows of each prize.
struct KindPage: View {
    let list: KindList
    @Environment(AppModel.self) private var app

    var body: some View {
        if let b = app.browse {
            Group { if list == .awards { PrizeShelves(session: b) } else { KindGrid(session: b, list: list) } }.id(ObjectIdentifier(b))
        } else { WaitingPage() }
    }
}

private struct KindGrid: View {
    let session: BrowseSession
    let list: KindList
    @State private var state = FilterState()
    @State private var asks = false
    @State private var narrowed: Narrowed?

    private var offer: FilterOffer {
        FilterOffer(kinds: list.kinds, genres: FilterOffer.genres(list.kinds), years: list.filter != nil, services: session.browsing.services)
    }

    var body: some View {
        GridScroll(title: list.name, large: true) { GridView(id: "grid", grid: narrowed.flatMap { $0.waits ? nil : $0.grid }) }
            .filters($state, offer, $asks)
            .onChange(of: state, initial: true) {
                if narrowed == nil {
                    let browsing = session.browsing, list = list
                    narrowed = Narrowed { s in GridModel(browsing.grid(list.wish(s), of: list.filter)) }
                }
                narrowed?.follow(state, always: true)
            }
    }
}

extension KindList {
    /// What is asked for: ten years stay the page's own, whatever else it is narrowed to.
    func wish(_ s: FilterState) -> TitleWish {
        var w = s.wish(kinds)
        if case .decade(let y) = self { w.decade = y }
        return w
    }
}

/// Each prize with the titles that won it.
private struct PrizeShelves: View {
    let session: BrowseSession
    @State private var won: [(award: Award, films: [TitleRef])] = []
    @State private var tries = 0
    /// Asked for all, and none came.
    @State private var failed = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.rows) {
                if won.isEmpty, !failed { ForEach(0..<4, id: \.self) { _ in ShelfWaiting(title: nil) } }
                ForEach(won, id: \.award.id) { w in
                    TitleShelf(id: "award-\(w.award.id)", title: Words.current.text(w.award.name), items: Array(w.films.prefix(20)), more: { Way.shared.open(.award(w.award), from: nil) })
                }
            }
            .padding(.top, 8).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden).background(Theme.canvas).navigationTitle(KindList.awards.name).navigationBarTitleDisplayMode(.large)
        .overlay { if failed { Failed(why: .unreachable) { failed = false; tries += 1 } } }
        .task(id: tries) {
            guard won.isEmpty else { return }
            let history = session.extras.history
            for a in await session.extras.lists.awards() where !a.isAnime {
                let films = await history.summary(a).films.map(TitleRef.init)
                guard !Task.isCancelled else { return }
                if !films.isEmpty { withAnimation(Motion.quick) { won.append((a, films)) } }
            }
            failed = won.isEmpty
        }
    }
}
