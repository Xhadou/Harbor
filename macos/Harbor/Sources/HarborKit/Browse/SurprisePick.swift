import Foundation

/// "Surprise me" on Discover (views/discover/surprise-me.tsx): one of what the page has, never the
/// same twice in a row, and only films not seen yet where that is asked for.
public struct SurprisePick: Sendable {
    /// Whether films already seen are left out; one choice for this Mac, as in the current app.
    public static let hidesKey = "harbor.discover.surprise.hide-watched-movies.v1"

    private var last: String?

    public init() {}

    /// Shows stay: that they were begun or seen says nothing of the next evening.
    public static func eligible<T: Identifiable>(_ pool: [T], hidesWatched: Bool, watched: (T) -> Bool) -> [T] where T.ID == String {
        var seen = Set<String>()
        return pool.filter { seen.insert($0.id).inserted && !(hidesWatched && watched($0)) }
    }

    public mutating func next<T: Identifiable>(of list: [T], using numbers: inout some RandomNumberGenerator) -> T? where T.ID == String {
        let others = list.filter { $0.id != last }
        let pick = (others.isEmpty ? list : others).randomElement(using: &numbers)
        last = pick?.id
        return pick
    }
}
