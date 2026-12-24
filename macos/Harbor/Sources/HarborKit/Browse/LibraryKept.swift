import Foundation

/// How My Library was left, under the released app's names: this Mac's, whoever watches.
public struct LibraryKept: Sendable {
    private let store: Store
    public static let hide = "harbor.library.hide-watched", view = "harbor.history.view", flatHistory = "harbor.history.flat", flatSaved = "harbor.watchlist.flat"

    public init(_ store: Store) { self.store = store }

    /// What `hideWatched`, `episodes` and `byDate` were when Harbor was last used.
    public func fill(_ v: inout LibraryView, history: Bool) {
        v.hideWatched = !history && store.string(Self.hide) == "1"
        v.episodes = history && store.string(Self.view) == "episodes"
        v.byDate = store.string(history ? Self.flatHistory : Self.flatSaved) != "1"
    }

    public func keep(_ v: LibraryView, history: Bool) {
        if history { store.set(v.episodes ? "episodes" : "posters", for: Self.view) } else { store.set(v.hideWatched ? "1" : "0", for: Self.hide) }
        store.set(v.byDate ? "0" : "1", for: history ? Self.flatHistory : Self.flatSaved)
    }
}

/// The titles of the banner over the library (library/featured-picks.ts): four at random from what
/// the open tab shows, those with a picture first, the same ones for as long as Harbor runs.
public struct LibraryFeatured: Sendable {
    public static let count = 4
    private var chosen: [String: [String]] = [:]

    public init() {}

    public mutating func pick(_ titles: [(id: String, art: Bool)], tab: String, count: Int = Self.count, using random: inout some RandomNumberGenerator) -> [String] {
        var seen = Set<String>()
        let all = titles.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
        guard !all.isEmpty else { chosen[tab] = nil; return [] }
        var kept = (chosen[tab] ?? []).filter(seen.contains)
        if kept.count < count {
            let rest = all.filter { !kept.contains($0.id) }
            let more = rest.filter(\.art).shuffled(using: &random) + rest.filter { !$0.art }.shuffled(using: &random)
            kept += more.prefix(count - kept.count).map(\.id)
        }
        chosen[tab] = Array(kept.prefix(count))
        return chosen[tab]!
    }

    public mutating func pick(_ titles: [(id: String, art: Bool)], tab: String) -> [String] {
        var g = SystemRandomNumberGenerator()
        return pick(titles, tab: tab, using: &g)
    }
}
