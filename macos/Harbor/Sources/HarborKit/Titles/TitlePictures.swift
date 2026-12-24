extension Browsing {
    /// Pictures to stand behind a title one after another, the ones without words first voted.
    public func backdrops(tmdb id: String) async -> [String] {
        guard tmdb.hasKey, let t = Tmdb.tmdbId(id), let all = try? await tmdb.get("\(t.kind)/\(t.id)/images", ["include_image_language": "null"])["backdrops"]?.array else { return [] }
        return all.compactMap(\.object).filter { ($0["width"]?.looseInt ?? 0) >= 1280 }.prefix(8).compactMap { $0.content("file_path").map { "https://image.tmdb.org/t/p/original\($0)" } }
    }

    /// The best voted poster without lettering, tall enough for a phone's whole width; empty where TMDB has none,
    /// nil where it couldn't be asked.
    public func portrait(of id: String, type: String) async -> String? {
        guard tmdb.hasKey, let (kind, number, _) = await tmdbNumber(id, type), let o = try? await tmdb.get("\(kind)/\(number)/images", ["include_image_language": "null"]) else { return nil }
        return Self.portrait(among: o["posters"]?.array ?? [])
    }

    static func portrait(among posters: [JSON]) -> String {
        posters.compactMap(\.object).filter { $0.content("iso_639_1") == nil && ($0["width"]?.looseInt ?? 0) >= 780 && $0.content("file_path") != nil }
            .stableSorted { ($0.double("vote_average") ?? 0) > ($1.double("vote_average") ?? 0) }.first?.content("file_path").map { tmdbImage($0, "w1280") } ?? ""
    }
}
