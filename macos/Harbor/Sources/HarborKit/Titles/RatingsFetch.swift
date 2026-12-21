import Foundation

extension Ratings {
    /// A title's ratings from OMDb and MDBList, whichever of the two there is a key for; nil when
    /// neither answered.
    public static func fetch(_ http: HTTPClient, imdb: String, movie: Bool, omdbKey: String?, mdblistKey: String?) async -> TitleRatings? {
        guard imdb.startsWith("tt") else { return nil }
        @Sendable func ask(_ url: String) async -> JSON.Object? {
            guard let r = try? await http.send(HTTPRequest("GET", url)), (200..<300).contains(r.status) else { return nil }
            return r.json?.object
        }
        async let omdb: JSON.Object? = {
            guard let k = omdbKey?.trimmed.nilIfBlank else { return nil }
            return await ask("https://www.omdbapi.com/?i=\(imdb)&apikey=\(formEncoded([("k", k)]).dropFirst(2))")
        }()
        async let mdb: JSON.Object? = {
            guard let k = mdblistKey?.trimmed.nilIfBlank else { return nil }
            return await ask("https://api.mdblist.com/imdb/\(movie ? "movie" : "show")/\(imdb)?apikey=\(formEncoded([("k", k)]).dropFirst(2))")
        }()
        let (o, m) = await (omdb, mdb)
        let found = parse(omdb: o, mdb: m)
        return found.isEmpty ? nil : found
    }
}
