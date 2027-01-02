import HarborKit

/// What the numbered row before a search holds: what is watched this week, films and shows in turn.
enum SearchTrending {
    static let most = 10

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
