import HarborKit
import Observation
import SwiftUI

struct SagaItem: Identifiable, Equatable {
    var saga: Saga
    var backdrop: String?
    var id: String { "c\(saga.id)" }
}

/// TMDB's film collections: Discover's row and the Collections page. The picked ones come without
/// a picture or a count, so each card asks for its own when it is shown.
@MainActor
@Observable
final class SagasModel {
    struct Facts: Equatable { var backdrop: String?; var count: Int; var poster: String?; var stills: [String] = [] }
    /// What one of them plays, and the years it spans, once its card is rested on.
    struct Next: Equatable { var film: TitleRef?; var years: String? }

    let front: [SagaItem]
    /// Each card holds its own answer: several arriving in one turn, all drawn from here, left some cards as they were.
    @ObservationIgnored private var facts: [Int: Facts] = [:]
    @ObservationIgnored private var next: [Int: Next] = [:]
    @ObservationIgnored private var asked: [Int: Task<Facts?, Never>] = [:]
    @ObservationIgnored private let browsing: Browsing

    init(_ session: BrowseSession) {
        browsing = session.browsing
        front = Self.items(session.browsing.viewer.isKid ? [] : Array(collectionsCatalog.prefix(30).map { Saga(id: $0.id, name: $0.name) }))
    }

    static func items(_ s: [Saga]) -> [SagaItem] { s.map { SagaItem(saga: $0, backdrop: $0.backdrop) } }

    func art(_ s: Saga) -> String? { facts[s.id]?.backdrop ?? s.backdrop }
    func count(_ s: Saga) -> Int? { facts[s.id]?.count ?? s.count }

    func poster(_ s: Saga) -> String? { facts[s.id]?.poster }
    func next(_ s: Saga) -> Next? { next[s.id] }

    /// The next of its films to watch (collection-film.ts).
    func film(_ s: Saga, watched: (TitleRef) -> Bool) async -> Next? {
        guard let c = try? await browsing.saga(s.id, name: s.name) else { return nil }
        let found = Next(film: CollectionPick.film(c.parts, today: browsing.clock.today) { watched(TitleRef($0)) }.map { TitleRef($0) }, years: CollectionPick.years(c.parts))
        next[s.id] = found
        return found
    }

    /// What isn't known of it yet; nil where all of it is.
    func ask(_ s: Saga, poster: Bool = false) async -> Facts? {
        guard facts[s.id] == nil, s.backdrop == nil || s.count == nil || poster else { return facts[s.id] }
        let task = asked[s.id] ?? Task { [browsing] in
            guard let c = try? await browsing.saga(s.id, name: s.name) else { return nil }
            return Facts(backdrop: c.backdrop ?? c.parts.lazy.compactMap(\.background).first, count: c.parts.count, poster: c.poster, stills: Array(c.parts.compactMap(\.background).prefix(3)))
        }
        asked[s.id] = task
        let found = await task.value
        asked[s.id] = nil
        if let found { facts[s.id] = found }
        return found
    }
}

/// One view of the list of collections: all, a category, or a search.
@MainActor
@Observable
final class SagaListModel {
    private(set) var picked: [SagaItem] = []
    private(set) var found: [SagaItem] = []
    private(set) var loading = true
    private(set) var done = false
    private(set) var failure: BrowseFailure?
    @ObservationIgnored private let feed: SagaFeed
    @ObservationIgnored private var task: Task<Void, Never>?

    init(_ feed: SagaFeed) {
        self.feed = feed
        Task { take(await feed.shown) }
    }

    func more() {
        guard task == nil, !done else { return }
        loading = true
        task = Task { [weak self, feed] in
            let s = await feed.more()
            guard let self, !Task.isCancelled else { return }
            take(s)
            loading = false
            task = nil
        }
    }

    func stop() { task?.cancel(); task = nil }
    /// On with what `stop` broke off.
    func resume() { if loading { more() } }

    private func take(_ s: SagaFeed.Shown) {
        if picked.count != s.picked.count { picked = SagasModel.items(s.picked) }
        if found.count != s.found.count { found = SagasModel.items(s.found) }
        done = s.done
        failure = s.failure
    }
}
