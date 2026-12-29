import Foundation

/// Who is in a title and who made it, from a free source of IMDb's lists (imdbapi-details.ts): asked
/// where the profile has no TMDB key. Only for titles that go by IMDb's id.
public enum ImdbFree {
    private static let base = "https://api.imdbapi.dev/titles"

    public static func details(_ http: HTTPClient, imdb: String) async -> TitleExtras? {
        guard imdb.wholeMatch(of: /tt\d+/) != nil else { return nil }
        func ask(_ path: String) async -> JSON.Object? { await within(8_000) { try await http.getObject("\(base)/\(path)") } }
        async let title = ask(imdb)
        async let credits = ask("\(imdb)/credits")
        guard let t = await title else { return nil }
        return read(t, credits: await credits)
    }

    static func read(_ t: JSON.Object, credits: JSON.Object?) -> TitleExtras {
        let cast = (credits?.array("credits") ?? []).compactMap(\.object).filter { ["actor", "actress", "self"].contains($0.content("category")?.lowercased()) }
        var seen = Set<Int>()
        var out = TitleExtras(cast: cast.compactMap { c in
            guard let o = c.object("name"), let p = person(o), seen.insert(p.number).inserted else { return nil }
            return CastMember(name: p.name, character: c.array("characters")?.first?.content ?? "", photo: o["primaryImage"]?["url"].content, id: p.number)
        }, related: [], rating: t["rating"]?["aggregateRating"]?.looseDouble.flatMap { $0 > 0 ? Num.oneDecimal($0) : nil })
        out.name = t.content("primaryTitle")
        out.overview = t.content("plot")
        func people(_ key: String) -> [TitleFacts.Named] { (t.array(key) ?? []).compactMap(\.object).compactMap(person) }
        out.facts = TitleFacts(kind: t.content("type").map { $0.lowercased().hasPrefix("tv") && $0.lowercased() != "tvmovie" } == true ? "tv" : "movie", directors: people("directors"), writers: people("writers"))
        return out
    }

    /// IMDb's own number for a person, below nothing: TMDB doesn't know it, so there is no page to open.
    private static func person(_ o: JSON.Object) -> TitleFacts.Named? {
        guard let name = o.content("displayName"), let n = o.content("id").flatMap({ Int($0.drop { !$0.isNumber }) }) else { return nil }
        return .init(number: -n, name: name)
    }
}

extension TitleFacts {
    /// Only who made it.
    init(kind: String, directors: [Named], writers: [Named]) {
        self.kind = kind
        credits = [
            Credit(label: directors.count == 1 ? trKey("Director") : trKey("Directors"), people: directors),
            Credit(label: writers.count == 1 ? trKey("Writer") : trKey("Writers"), people: Array(writers.prefix(6))),
        ].filter { !$0.people.isEmpty }
        lines = []; services = []; isAnime = false
    }
}
