extension Browsing {
    /// Pictures to stand behind a title one after another, the ones without words first voted.
    public func backdrops(tmdb id: String) async -> [String] {
        guard tmdb.hasKey, let t = Tmdb.tmdbId(id), let all = try? await tmdb.get("\(t.kind)/\(t.id)/images", ["include_image_language": "null"])["backdrops"]?.array else { return [] }
        return all.compactMap(\.object).filter { ($0["width"]?.looseInt ?? 0) >= 1280 }.prefix(8).compactMap { $0.content("file_path").map { "https://image.tmdb.org/t/p/original\($0)" } }
    }
}
