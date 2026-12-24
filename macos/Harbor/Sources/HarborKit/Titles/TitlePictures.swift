extension Browsing {
    /// Pictures to stand behind a title one after another, the ones without words first voted.
    public func backdrops(tmdb id: String) async -> [String] {
        guard tmdb.hasKey, let t = Tmdb.tmdbId(id), let all = try? await tmdb.get("\(t.kind)/\(t.id)/images", ["include_image_language": "null"])["backdrops"]?.array else { return [] }
        return all.compactMap(\.object).filter { ($0["width"]?.looseInt ?? 0) >= 1280 }.prefix(8).compactMap { $0.content("file_path").map { "https://image.tmdb.org/t/p/original\($0)" } }
    }

    /// A title's pictures without lettering, both from one question; nil where TMDB couldn't be asked.
    public func textless(of id: String, type: String) async -> Textless? {
        guard tmdb.hasKey else { return nil }
        do {
            var at = Tmdb.tmdbId(id).map { "\($0.kind)/\($0.id)" }
            if at == nil, id.startsWith("tt") { at = try await title(imdb: id, type: type).map { "\($0.kind)/\($0.number)" } }
            guard let at else { return Textless() }
            return Textless(try await tmdb.get("\(at)/images", ["include_image_language": "null"]))
        } catch { return nil }
    }

    /// A film series', and the picture it usually has where there is none without lettering.
    public func textless(saga id: Int) async -> Textless? {
        guard tmdb.hasKey, let o = try? await tmdb.get("collection/\(id)", ["append_to_response": "images", "include_image_language": "null"]) else { return nil }
        let wide = o.object("images").map(Textless.init)?.wide ?? ""
        return Textless(wide: wide.isEmpty ? o.content("backdrop_path").map { tmdbImage($0, "w1280") } ?? "" : wide)
    }
}

/// Pictures for where a name stands on top: the best voted without lettering; empty where TMDB has none.
public struct Textless: Codable, Hashable, Sendable {
    /// A poster, tall enough for a phone's whole width.
    public var tall: String
    /// A backdrop.
    public var wide: String
    public var isEmpty: Bool { tall.isEmpty && wide.isEmpty }

    public init(tall: String = "", wide: String = "") { self.tall = tall; self.wide = wide }

    /// From TMDB's list of a title's images.
    init(_ images: JSON.Object) {
        func best(_ list: String, _ least: Int) -> String {
            (images.array(list) ?? []).compactMap(\.object).filter { $0.content("iso_639_1") == nil && ($0["width"]?.looseInt ?? 0) >= least && $0.content("file_path") != nil }
                .stableSorted { ($0.double("vote_average") ?? 0) > ($1.double("vote_average") ?? 0) }.first?.content("file_path").map { tmdbImage($0, "w1280") } ?? ""
        }
        self.init(tall: best("posters", 780), wide: best("backdrops", 1280))
    }
}
