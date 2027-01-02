import HarborKit

/// What the numbered row before a search holds: what is watched this week, films and shows in turn.
enum SearchTrending {
    static let most = 10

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
