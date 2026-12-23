import Foundation

extension Ratings {
    /// A title's ratings from OMDb and MDBList, whichever of the two there is a key for; nil when
    /// neither answered.
    public static func fetch(_ http: HTTPClient, imdb: String, movie: Bool, omdbKey: String?, mdblistKey: String?, list: Bool = false, budget: OmdbBudget = .shared) async -> TitleRatings? {
        guard imdb.startsWith("tt") else { return nil }
        @Sendable func ask(_ url: String) async -> JSON.Object? {
            guard let r = try? await http.send(HTTPRequest("GET", url)), (200..<300).contains(r.status) else { return nil }
            return r.json?.object
        }
        async let omdb: JSON.Object? = {
            guard let k = omdbKey?.trimmed.nilIfBlank else { return nil }
            return await omdbObject(http, "i=\(imdb)", key: k, list: list, budget: budget)
        }()
        async let mdb: JSON.Object? = {
            guard let k = mdblistKey?.trimmed.nilIfBlank else { return nil }
            return await ask("https://api.mdblist.com/imdb/\(movie ? "movie" : "show")/\(imdb)?apikey=\(formEncoded([("k", k)]).dropFirst(2))")
        }()
        let (o, m) = await (omdb, mdb)
        let found = parse(omdb: o, mdb: m)
        return found.isEmpty ? nil : found
    }

    /// Everything asked of OMDb goes through here, so its day is counted.
    static func omdbObject(_ http: HTTPClient, _ query: String, key: String, list: Bool = false, budget: OmdbBudget = .shared) async -> JSON.Object? {
        guard budget.allows(list: list), let r = try? await http.send(HTTPRequest("GET", "https://www.omdbapi.com/?\(query)&\(formEncoded([("apikey", key)]))")) else { return nil }
        budget.took(r)
        return r.ok ? r.json?.object : nil
    }
}
