import Foundation

/// Where a film or an episode of a playlist was left. It is no title anybody else knows, so it stays
/// on this Mac: not in the library, Continue Watching or on a tracker.
public struct VodPlace: Sendable, Hashable {
    public var ms: Int
    public var of: Int
    public var at: Int

    public init(ms: Int, of: Int, at: Int) { self.ms = ms; self.of = of; self.at = at }

    /// Watched to nine tenths counts as seen (episode-row.tsx).
    public static let seenAt = 0.9
    public var share: Double { of > 0 ? min(1, Double(ms) / Double(of)) : 0 }
    public var isSeen: Bool { share >= Self.seenAt }
    /// Where to go on; nothing for one that was seen.
    public var resumeMs: Int? { isSeen || ms < 5_000 ? nil : ms }
}

extension LiveShelf {
    public static let maxPlaces = 1_000
    private static let placesKey = "harbor.iptv.places.v1"

    public var places: [String: VodPlace] {
        Dictionary((json(Self.placesKey)?.object ?? JSON.Object()).compactMap { k, v in
            guard let ms = v["ms"]?.int, let of = v["of"]?.int else { return nil }
            return (k, VodPlace(ms: ms, of: of, at: v["at"]?.int ?? 0))
        }) { $1 }
    }

    public func save(places: [String: VodPlace]) {
        let kept = places.sorted { ($0.value.at, $1.key) > ($1.value.at, $0.key) }.prefix(Self.maxPlaces)
        put(Self.placesKey, .object(JSON.Object(kept.map { ($0.key, .object(JSON.Object([("ms", JSON($0.value.ms)), ("of", JSON($0.value.of)), ("at", JSON($0.value.at))]))) })))
    }
}

extension VodSeries {
    public func videoId(_ e: VodEpisode) -> String { "\(id):\(e.season):\(e.episode)" }

    /// An episode's own name. A playlist often has only the series' for it, which its number says better.
    public func name(of e: VodEpisode) -> String? {
        e.episode > 0 && (e.title.isEmpty || e.title.localizedCaseInsensitiveCompare(title) == .orderedSame) ? nil : e.title
    }
}

extension VodLibrary {
    /// Names as they are searched, once for all: a playlist can hold a hundred thousand films.
    public struct Names: Sendable {
        private(set) var films: [String]
        private(set) var series: [String]
        /// The films' names of a part, or the series'.
        public mutating func take(_ other: Names, films only: Bool) { if only { films = other.films } else { series = other.series } }
        public init(_ l: VodLibrary) { films = l.films.map { ArabicText.normalized($0.title) }; series = l.series.map { ArabicText.normalized($0.title) } }
    }

    public func films(_ query: String, _ names: Names) -> [VodFilm] { Self.find(films, names.films, query) }
    public func series(_ query: String, _ names: Names) -> [VodSeries] { Self.find(series, names.series, query) }

    private static func find<T>(_ all: [T], _ names: [String], _ query: String) -> [T] {
        let q = ArabicText.normalized(query.trimmingCharacters(in: .whitespaces))
        guard !q.isEmpty, all.count == names.count else { return all }
        return all.indices.filter { names[$0].utf8Contains(q) }.map { all[$0] }
    }
}

/// Posters TMDB has for what a playlist only names (vod-enrich.ts).
extension TmdbBrowse {
    public func poster(film: Bool, name: String, year: Int?) async throws -> String? {
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        var p = ["query": name, "include_adult": "false"]
        if let year { p[film ? "year" : "first_air_date_year"] = String(year) }
        return try await get(film ? "search/movie" : "search/tv", p)["results"]?.array?.first?["poster_path"]?.string.map { tmdbImage($0, "w342") }
    }
}
