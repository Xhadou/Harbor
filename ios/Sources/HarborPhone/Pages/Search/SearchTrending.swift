import HarborKit

/// What the numbered row before a search holds: what is watched this week, films and shows in turn.
enum SearchTrending {
    static let most = 10

    /// The two lists, with what might be seen when they were fetched.
    struct Lists: Equatable {
        var rules = "", movies: [TitleRef] = [], shows: [TitleRef] = []

        /// As they are under `now`: after other rules, nothing.
        func under(_ now: String) -> Lists { rules == now ? self : Lists(rules: now) }
        /// A fetch that fails keeps what was fetched under the same rules.
        func taking(movies: [TitleRef], shows: [TitleRef], under now: String) -> Lists {
            movies.isEmpty && shows.isEmpty ? under(now) : Lists(rules: now, movies: movies, shows: shows)
        }
    }

    /// The pills before anything is typed only narrow the row: without a row there are none.
    static func pills(_ offered: [SearchScope], movies: [TitleRef], shows: [TitleRef], locked: Set<Place>) -> [SearchScope] {
        mix(movies: movies, shows: shows, scope: .all, locked: locked).isEmpty ? [] : offered.filter { $0 != .people }
    }

    static func mix(movies: [TitleRef], shows: [TitleRef], scope: SearchScope, locked: Set<Place>) -> [TitleRef] {
        let films = scope == .shows ? [] : movies, series = scope == .movies ? [] : shows
        var seen = Set<String>(), out: [TitleRef] = []
        for i in 0..<max(films.count, series.count) {
            for list in [films, series] where i < list.count && out.count < most {
                let t = list[i]
                if !t.held(by: locked), seen.insert(t.id).inserted { out.append(t) }
            }
        }
        return out
    }
}

extension SearchScope {
    /// A picked pill whose kind got locked leaves everything.
    func within(_ offered: [SearchScope]) -> SearchScope { offered.contains(self) ? self : .all }
}
