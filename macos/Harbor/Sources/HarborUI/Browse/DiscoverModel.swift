import HarborKit
import Observation
import SwiftUI

/// What Discover has between its rows besides titles: the lists that come with the app, the day's
/// queue and the critics' pick.
@MainActor
@Observable
final class DiscoverModel {
    private(set) var rows: [CuratedList] = []
    private(set) var shelf: [CuratedList] = []
    private(set) var awards: [Award] = []
    private(set) var studios: [Brand] = []
    private(set) var networks: [Brand] = []
    /// Nil until it is known whether there is one.
    private(set) var pick: TitleRef??
    private(set) var facts: CriticFacts? { didSet { review = 0; read() } }
    /// Which of its reviews is shown, and its words.
    private(set) var review = 0
    private(set) var words: CriticWords?
    /// What other critics gave it.
    private(set) var ratings: TitleRatings?
    let queue: QueueModel
    let lists = BundledLists()
    let history: Awards
    /// Weak, and kept for the length of a load: a page may outlast its session (see PeopleModel).
    @ObservationIgnored private weak var session: BrowseSession?
    @ObservationIgnored private var began = false
    /// The critics' films, the one shown first.
    @ObservationIgnored private var picks: [Meta] = []

    init(_ session: BrowseSession) {
        self.session = session
        queue = QueueModel(session)
        history = Awards(lists)
    }

    /// The lists are read from the app itself, so they are there before the page's first titles.
    func load() {
        guard awards.isEmpty else { return }
        Task { [lists] in
            async let l = lists.lists(), a = lists.awards(), s = lists.brands(.studio), n = lists.brands(.network)
            let (all, awards, studios, networks) = await (l, a, s, n)
            rows = all.filter(\.isRow)
            shelf = all.filter { !$0.isRow }
            (self.awards, self.studios, self.networks) = (awards, Array(studios.prefix(18)), Array(networks.prefix(18)))
        }
    }

    /// Asked for once the page's own rows are there.
    func start(hero: [TitleRef]) {
        guard let session, !began else { return }
        began = true
        queue.load()
        Task { [session] in
            let browsing = session.browsing
            picks = await browsing.criticsPicks(seen: session.seen, not: Set(hero.map(\.id)))
            await showPick()
        }
    }

    func turn(_ by: Int) {
        guard let n = facts?.reviews.count, n > 0 else { return }
        review = (review + by + n) % n
        read()
    }

    private func read() {
        let text = facts.flatMap { f in f.reviews.indices.contains(review) ? f.reviews[review].excerpt : f.tagline ?? f.overview }
        words = text.map { CriticWords($0, people: facts?.people ?? []) }
    }

    private func showPick() async {
        guard let session else { return }
        let found = picks.first
        withAnimation(Motion.quick) { facts = nil; ratings = nil; pick = .some(found.map(TitleRef.init)) }
        guard let found else { return }
        let f = await session.browsing.criticFacts(found)
        guard picks.first?.id == found.id else { return }
        withAnimation(Motion.quick) { facts = f }
        Task {
            var m = found
            m.id = await session.resolved(TitleRef(found)).id
            guard m.id.hasPrefix("tt"), let r = await session.ratings(m), picks.first?.id == found.id else { return }
            withAnimation(Motion.quick) { ratings = r }
        }
        if let known = pick.flatMap({ $0 }), known.logoArt == nil, let logo = await session.resolved(known).logoArt, picks.first?.id == found.id { withAnimation(Motion.quick) { pick = .some(known.with(logo: logo)) } }
    }

    /// What was watched since leaves the queue, and the critics' next film takes the place of one that was.
    func drop(_ gone: (Meta) -> Bool, queueOpen: Bool) {
        guard began else { return }
        queue.drop(gone, but: queueOpen)
        guard let first = picks.first else { return }
        picks.removeAll(where: gone)
        if picks.first?.id != first.id { Task { await showPick() } }
    }

    func kept(_ id: String) -> CuratedList? { rows.first { $0.id == id } ?? shelf.first { $0.id == id } }
}

extension TitleRef {
    func with(logo: String) -> TitleRef { var t = self; t.logo = logo; return t }
}

extension CuratedList {
    var shownTitle: String { Words.current.text(title) }
}

extension CuratedList {
    func badges(_ items: [Item]) -> [String: String] { items.reduce(into: [:]) { out, i in out[i.imdb] = badge(i) } }
}
