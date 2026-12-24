import Foundation

/// How a season looks on the shelf above an anime's episodes (tvdb-season-details.ts).
public struct SeasonLook: Hashable, Sendable {
    public var poster: String?
    /// Wide, for behind its words.
    public var backdrop: String?
    public init(poster: String? = nil, backdrop: String? = nil) { self.poster = poster; self.backdrop = backdrop }
}

/// What a season is about, and in which language that is said; nil where nobody says.
public struct SeasonStory: Hashable, Sendable {
    public var text: String
    public var language: String?
    public init?(_ text: String?, _ language: String? = nil) {
        guard let t = text?.trimmed.nilIfBlank else { return nil }
        self.text = t; self.language = language
    }

    /// In the profile's language, else in English, else what comes without saying (selectSeasonSynopsis).
    public static func best(_ all: [SeasonStory?], in language: String) -> SeasonStory? {
        let all = all.compactMap { $0 }
        for l in [language, "en"] { if let hit = all.first(where: { $0.language == l }) { return hit } }
        return all.first { $0.language == nil }
    }
}

/// A season as TMDB lists it with the show.
public struct TmdbSeason: Hashable, Sendable {
    public var number: Int
    public var name: String?
    public var overview: String?
    public var poster: String?
    public var aired: String?
}

extension Tvdb {
    private static func slug(_ kind: TvdbOrder.Kind) -> String { kind == .aired ? "official" : kind.rawValue }
    private func whole(_ remote: String) async -> JSON? { await series(remote).asyncMap { await get("/series/\($0)/extended") } ?? nil }

    /// The seasons' posters and wide pictures, all from the show's one list of artwork.
    public func looks(_ remote: String, _ kind: TvdbOrder.Kind, language: String) async -> [Int: SeasonLook] {
        guard let show = await whole(remote) else { return [:] }
        let art = (show["artworks"]?.array ?? []).compactMap(\.object)
        var out: [Int: SeasonLook] = [:]
        for s in (show["seasons"]?.array ?? []).compactMap(\.object) where s.object("type")?.content("type") == Self.slug(kind) {
            guard let n = s.int("number"), let id = s.int("id") else { continue }
            let own = art.filter { $0.int("seasonId") == id }
            out[n] = SeasonLook(poster: Self.poster(own, default: s["image"], language), backdrop: Self.backdrop(own))
        }
        return out
    }

    /// The best in the language, in English, without words on it, or of no language; then the season's own picture (pickSeasonPoster).
    static func poster(_ art: [JSON.Object], default own: JSON?, _ language: String) -> String? {
        func upright(_ image: JSON?, _ w: Double = 0, _ h: Double = 0) -> String? {
            guard let url = picture(image), url.firstMatch(of: /(?i)\/(?:backgrounds|fanart|icons|clearlogos?)\//) == nil, !(w > 0 && h > 0 && w >= h) else { return nil }
            return url
        }
        let all = art.compactMap { a -> (o: JSON.Object, url: String)? in
            a.int("type") == 7 ? upright(a["image"], a.double("width") ?? 0, a.double("height") ?? 0).map { (a, $0) } : nil
        }.stableSorted { ($0.o.double("score") ?? 0) > ($1.o.double("score") ?? 0) }
        func of(_ code: String) -> String? { all.first { ($0.o.content("language") ?? "").lowercased() == code }?.url }
        return of(language) ?? of("eng") ?? all.first { $0.o["includesText"]?.bool == false }?.url ?? of("") ?? upright(own) ?? all.first?.url
    }

    /// Posters, icons and banners stay out: only what is about as wide as a screen.
    static func backdrop(_ art: [JSON.Object]) -> String? {
        art.filter { a in
            guard let w = a.double("width"), let h = a.double("height"), h > 0, picture(a["image"]) != nil else { return false }
            return (1.4...2).contains(w / h)
        }.stableSorted { ($0.double("score") ?? 0) > ($1.double("score") ?? 0) }.first.flatMap { picture($0["image"]) }
    }

    /// What it says of a season, in the language or in English. Harbor's service only passes on the show's own list, with the stories in one language at a time.
    public func story(_ remote: String, _ kind: TvdbOrder.Kind, season n: Int, language code: String) async -> SeasonStory? {
        let wanted = Self.language(code), base = wanted == "eng" ? "en" : code.lowercased().substringBefore("-")
        guard let id = await series(remote) else { return nil }
        func find(_ data: JSON?) -> JSON.Object? { data?["seasons"]?.array?.compactMap(\.object).first { $0.object("type")?.content("type") == Self.slug(kind) && $0.int("number") == n } }
        if hasKey {
            guard let s = find(await get("/series/\(id)/extended?short=true")), let sid = s.int("id") else { return nil }
            async let mine = wanted == "eng" ? nil : get("/seasons/\(sid)/translations/\(wanted)")
            let english = SeasonStory(await get("/seasons/\(sid)/translations/eng")?["overview"]?.content, "en")
            if let own = SeasonStory(await mine?["overview"]?.content, base), own.text != english?.text { return own }
            return english
        }
        for (l, name) in wanted == "eng" ? [("eng", "en")] : [(wanted, base), ("eng", "en")] {
            guard let s = find(await get("/series/\(id)/extended?short=true&overviewLang=\(l)")) else { continue }
            // Without a translation it answers with the original, which most can't read. Several languages can stand in one entry.
            let has = s.array("overviewTranslations")?.flatMap { ($0.content ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) } }
            if let has, !has.contains(l) { continue }
            if let story = SeasonStory(s.content("overview"), name), name != "en" || Self.isReadable(story.text) { return story }
        }
        return nil
    }
}

extension EpisodeBook {
    /// What TMDB says of one season, by the languages it has that in.
    public func story(_ show: String, season n: Int, language code: String) async -> SeasonStory? {
        let base = code.lowercased().substringBefore("-").nilIfBlank ?? "en", region = code.contains("-") ? code.split(separator: "-").last.map { $0.uppercased() } : nil
        guard let all = try? await tmdb.get("tv/\(show)/season/\(n)/translations").array("translations")?.compactMap(\.object) else { return nil }
        let own = all.filter { $0.content("iso_3166_1") == region } + all.filter { $0.content("iso_3166_1") != region }
        return SeasonStory.best(own.map { SeasonStory($0.object("data")?.content("overview"), $0.content("iso_639_1")?.lowercased() ?? "und") }, in: base)
    }
}
