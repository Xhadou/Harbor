import Foundation

/// "Surprise me" in search (surprise-me.ts): any well liked or much watched title, not one of the profile's
/// own and not one it was given in the last two weeks.
public struct SurpriseMemory: Sendable {
    static let key = "harbor.surprise.recent.v1"
    private static let days = 14, most = 80
    private let store: Store
    private let now: @Sendable () -> Int

    public init(_ store: Store, now: @escaping @Sendable () -> Int = { nowMs() }) { self.store = store; self.now = now }

    private var entries: [(id: String, at: Int)] {
        (store.string(Self.key).flatMap { try? JSON(parsing: $0) }?.array ?? []).compactMap { e in
            guard let id = e["id"]?.string, let at = e["at"]?.looseInt, now() - at < Self.days * 86_400_000 else { return nil }
            return (id, at)
        }
    }

    public var given: Set<String> { Set(entries.map(\.id)) }

    public func add(_ id: String) {
        let next = [(id: id, at: now())] + entries.filter { $0.id != id }
        store.set(JSON.array(next.prefix(Self.most).map { ["id": .string($0.id), "at": JSON($0.at)] }).serialized, for: Self.key)
    }
}

extension Browsing {
    /// `leaves`: not to be given. `liked`: genres the profile saves most of, whose best are asked for as well.
    public func surprise(leaves: Set<String>, liked: [String] = [], hidesAnimation: Bool = false) async -> Meta? {
        if tmdb.hasKey {
            let ids = liked.compactMap(Genres.movieId).prefix(2).map(String.init).joined(separator: ",")
            let shows = liked.compactMap(Genres.tvId).prefix(2).map(String.init).joined(separator: ",")
            func best(_ genres: String, _ votes: String) -> [String: String] { ["with_genres": genres, "sort_by": "vote_average.desc", "vote_count.gte": votes] }
            let pool = await withTaskGroup(of: [BrowseTitle].self) { group in
                for kind in ["movie", "tv"] {
                    for today in [false, true] { group.addTask { (try? await tmdb.trending(kind, today: today)) ?? [] } }
                    for (list, pages) in [("top_rated", 5), ("popular", 4)] { group.addTask { (try? await tmdb.titles("\(kind)/\(list)", kind: kind, ["page": String(Int.random(in: 1...pages))])) ?? [] } }
                }
                if !ids.isEmpty { group.addTask { (try? await tmdb.discover("movie", best(ids, "300"), page: .random(in: 1...6))) ?? [] } }
                if !shows.isEmpty { group.addTask { (try? await tmdb.discover("tv", best(shows, "150"), page: .random(in: 1...6))) ?? [] } }
                return await group.reduce(into: []) { $0 += $1 }
            }
            var seen = Set<String>()
            let pick = pool.filter { !(hidesAnimation && $0.genreIds.contains(16)) }.cards.filter { seen.insert($0.id).inserted && !leaves.contains($0.id) }.randomElement()
            if let pick { return pick }
        }
        async let films = try? cinemeta.top("movie"), series = try? cinemeta.top("series")
        let all = await (films ?? []) + (series ?? [])
        return shown(all).filter { !leaves.contains($0.id) && !(hidesAnimation && $0.genres.contains("Animation")) }.randomElement()
    }
}
