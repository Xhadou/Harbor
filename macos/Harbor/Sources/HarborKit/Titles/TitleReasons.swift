import Foundation

/// A film several of the same people behind the camera made (wikidata-graph.ts).
public struct SharedCrewFilm: Codable, Hashable, Sendable {
    public var tmdb: Int
    public var name: String
    public var shared: Int
    public var who: [String]
    public var id: String { "tmdb:movie:\(tmdb)" }
}

/// Why a title stands among those like it (use-graph-reasons.ts).
public struct TitleReason: Hashable, Sendable {
    public enum Why: Hashable, Sendable { case source, crew(Int) }
    public var why: Why
    /// The work, or who they are.
    public var detail: String?
    public var rank: Int

    /// By the titles' ids. People weigh more than a book.
    public static func of(_ family: Adaptation?, _ crew: [SharedCrewFilm]) -> [String: TitleReason] {
        var out: [String: TitleReason] = [:]
        for v in family?.versions ?? [] { out[v.id] = TitleReason(why: .source, detail: family?.title, rank: 1) }
        for f in crew { out[f.id] = TitleReason(why: .crew(f.shared), detail: f.who.joined(separator: ", "), rank: 100 + f.shared) }
        return out
    }

    /// The ones with a reason first, in each of the two lists a row is joined of.
    public static func ordered(_ all: [Meta], first: Int, by reasons: [String: TitleReason]) -> [Meta] {
        guard !reasons.isEmpty else { return all }
        let cut = min(max(first, 0), all.count)
        return [all[..<cut], all[cut...]].flatMap { l in Array(l).stableSorted { (reasons[$0.id]?.rank ?? 0) > (reasons[$1.id]?.rank ?? 0) } }
    }
}

extension TitleBackgrounds {
    private struct Crew: Codable { var at: Int; var films: [SharedCrewFilm] }

    /// Films at least three of its crew worked on too, those with most of them first.
    public func sharedCrew(of imdb: String) async -> [SharedCrewFilm] {
        guard imdb.wholeMatch(of: /tt\d+/) != nil else { return [] }
        let name = "crew:\(imdb)"
        if let k = store.string(name).flatMap({ try? JSONDecoder().decode(Crew.self, from: Data($0.utf8)) }), clock() - k.at < Self.month { return k.films }
        guard let rows = await ask(Self.crew(imdb)) else { return [] }
        let films = Self.films(rows)
        if let text = try? JSONEncoder().encode(Crew(at: clock(), films: films)) { store.set(String(decoding: text, as: UTF8.self), for: name) }
        return films
    }

    static func films(_ rows: [JSON.Object]) -> [SharedCrewFilm] {
        func s(_ r: JSON.Object, _ k: String) -> String? { r.object(k)?.content("value")?.trimmed.nilIfBlank }
        return rows.compactMap { r in
            guard let n = s(r, "tmdb").flatMap(Int.init), let name = s(r, "otherLabel"), !name.startsWith("http"), let shared = s(r, "shared").flatMap(Int.init), shared > 0 else { return nil }
            return SharedCrewFilm(tmdb: n, name: name, shared: shared, who: (s(r, "who") ?? "").components(separatedBy: " | ").map(\.trimmed).filter { !$0.isEmpty && !$0.startsWith("http") })
        }
    }

    private static func crew(_ imdb: String) -> String {
        """
        SELECT ?other ?otherLabel ?tmdb (COUNT(DISTINCT ?person) AS ?shared) (GROUP_CONCAT(DISTINCT ?personLabel; separator=" | ") AS ?who) WHERE {
          ?f wdt:P345 "\(imdb)" .
          VALUES ?role { wdt:P57 wdt:P344 wdt:P86 wdt:P1040 wdt:P2554 wdt:P2515 wdt:P58 }
          ?f ?role ?person .
          ?other ?role ?person .
          ?other wdt:P31 wd:Q11424 ; wdt:P4947 ?tmdb .
          FILTER(?other != ?f)
          SERVICE wikibase:label { bd:serviceParam wikibase:language "en,mul". ?other rdfs:label ?otherLabel . ?person rdfs:label ?personLabel }
        }
        GROUP BY ?other ?otherLabel ?tmdb
        HAVING(COUNT(DISTINCT ?person) >= 3)
        ORDER BY DESC(?shared)
        LIMIT 12
        """
    }
}
