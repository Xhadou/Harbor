import Foundation

/// What the collection editor's own search shows (community-editor.tsx): the first two dozen of
/// what was found, each title once.
public enum CollectionSearch {
    public enum Kind: String, CaseIterable, Sendable { case all, movies, series }

    public static let most = 24

    /// Films first, then shows. Many films leave the shows half the places at least, where there are as many.
    public static func first(movies: [Meta], shows: [Meta]) -> [Meta] {
        var seen = Set<String>()
        let films = movies.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }, series = shows.filter { !$0.id.isEmpty && seen.insert($0.id).inserted }
        let films24 = films.prefix(max(most - series.count, most / 2))
        return Array(films24 + series.prefix(most - films24.count))
    }

    public static func of<T>(_ kind: Kind, _ all: [T], isMovie: (T) -> Bool) -> [T] {
        switch kind {
        case .all: all
        case .movies: all.filter(isMovie)
        case .series: all.filter { !isMovie($0) }
        }
    }
}
