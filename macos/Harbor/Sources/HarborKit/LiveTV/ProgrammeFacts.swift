import Foundation

/// What TMDB knows of a programme of the guide (use-program-meta.ts).
public struct ProgrammeFacts: Sendable, Hashable {
    public struct Face: Sendable, Hashable { public var name: String; public var character: String; public var photo: String? }

    public var name: String
    public var poster: String?
    public var year: String?
    public var score: Double?
    public var minutes: Int?
    public var genres: [String]
    public var overview: String?
    public var cast: [Face]
    public var directors: [String]

    /// A guide's title without what the station wrote around it, and the year where it ends in one.
    static func query(_ raw: String) -> (words: String, year: Int?) {
        var s = raw.trimmed
        s = s.replacing(/(?i)\s*[\[(]\s*(?:hd|sd|4k|uhd|cc|new|live|repeat|r|s\d+\s*e\d+)\s*[\])]\s*/, with: " ")
        s = s.replacing(/(?i)^(?:live|new|encore|repeat|premiere|season premiere|series premiere)\s*[:\-–]\s*/, with: "")
        s = s.replacing(/(?i)\s*[,(-]\s*(?:part|pt\.?|ep\.?|episode)\s*\d+\s*\)?$/, with: "")
        var year: Int?
        if let m = s.firstMatch(of: /\s*[(\[]?((?:19|20)\d{2})[)\]]?\s*$/), let n = Int(m.1), n <= Calendar.current.component(.year, from: .now) + 2 {
            let before = String(s[..<m.range.lowerBound]).trimmed
            // "1917" is the whole name of a film.
            if !before.isEmpty { year = n; s = before }
        }
        return (s.replacing(/\s{2,}/, with: " ").trimmed, year)
    }

    /// News and the like have no page anywhere.
    static func isWorth(_ q: String) -> Bool {
        guard (3...90).contains(q.count), q.contains(where: \.isLetter) else { return false }
        return !q.contains(/(?i)^(?:news|sports?|weather|paid programming|to be announced|tba|tbd|no information|off air|closed)$/)
            && !q.contains(/(?i)\b(?:news ?(?:at|tonight|hour|desk|now)|newsroom|headlines|sportscenter|top stories)\b/)
            && !q.contains(/(?i)^us\|/)
    }

    init?(_ raw: JSON.Object, film: Bool) {
        guard let n = raw.content(film ? "title" : "name") else { return nil }
        name = n
        poster = raw.content("poster_path").map { tmdbImage($0, "w185") }
        year = raw.content(film ? "release_date" : "first_air_date").map { String($0.prefix(4)) }
        score = raw["vote_average"]?.looseDouble.flatMap { $0 > 0 ? $0 : nil }
        minutes = (raw["runtime"]?.looseInt ?? raw["episode_run_time"]?.array?.first?.looseInt).flatMap { $0 > 0 ? $0 : nil }
        genres = (raw["genres"]?.array ?? []).compactMap { $0.object?.content("name") }
        overview = raw.content("overview")
        let credits = raw["credits"]?.object
        cast = (credits?["cast"]?.array ?? []).compactMap(\.object).stableSorted { ($0["order"]?.looseInt ?? 99) < ($1["order"]?.looseInt ?? 99) }.prefix(5).compactMap { c in
            c.content("name").map { Face(name: $0, character: c.content("character") ?? "", photo: c.content("profile_path").map { tmdbImage($0, "w185") }) }
        }
        var seen = Set<String>()
        directors = Array((credits?["crew"]?.array ?? []).compactMap(\.object).filter { $0.content("job") == "Director" || $0.content("department") == "Directing" }
            .compactMap { $0.content("name") }.filter { seen.insert($0).inserted }.prefix(2))
    }
}

extension TmdbBrowse {
    /// A show of that name, else a film; nil when TMDB has neither. Throws when it can't be asked.
    public func programme(_ title: String) async throws -> ProgrammeFacts? {
        let (words, year) = ProgrammeFacts.query(title)
        guard ProgrammeFacts.isWorth(words) else { return nil }
        for film in [false, true] {
            var p = ["query": words, "include_adult": "false"]
            if let year { p[film ? "year" : "first_air_date_year"] = String(year) }
            let hits = (try await get(film ? "search/movie" : "search/tv", p)["results"]?.array ?? []).compactMap(\.object)
            guard let hit = hits.first(where: { $0.content(film ? "title" : "name")?.lowercased() == words.lowercased() }) ?? hits.first, let id = hit["id"]?.looseInt else { continue }
            return ProgrammeFacts(try await get("\(film ? "movie" : "tv")/\(id)", ["append_to_response": "credits"]), film: film)
        }
        return nil
    }
}
