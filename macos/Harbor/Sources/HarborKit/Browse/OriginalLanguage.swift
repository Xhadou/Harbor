import Foundation

/// The language a film or show was made in, for "Original" as the audio language (original-language.ts).
extension Browsing {
    /// Empty where nobody says, or where several are said; nil where it couldn't be asked.
    public func originalLanguage(id: String, type: String, imdb: String?) async -> String? {
        let imdb = id.hasPrefix("tt") ? id.substringBefore(":") : imdb
        var asked = false
        if tmdb.hasKey, id.hasPrefix("tmdb:") || imdb != nil {
            if let l = await languages(of: [(Tmdb.tmdbId(id) != nil ? id : imdb ?? id, type)]).first?.value {
                asked = true
                if !l.isEmpty { return l }
            }
        }
        guard let imdb, imdb.wholeMatch(of: /tt\d+/) != nil else { return asked ? "" : nil }
        if let l = await wikidata(imdb) {
            asked = true
            if !l.isEmpty { return l }
        }
        return asked ? "" : nil
    }

    private func wikidata(_ imdb: String) async -> String? {
        let query = """
            SELECT ?iso1 ?iso3 ?langLabel WHERE { ?title wdt:P345 "\(imdb)" . ?title wdt:P364 ?lang . OPTIONAL { ?lang wdt:P218 ?iso1 . } OPTIONAL { ?lang wdt:P220 ?iso3 . } \
            SERVICE wikibase:label { bd:serviceParam wikibase:language "en,mul" . } } LIMIT 10
            """
        let r = try? await http.send(HTTPRequest("GET", "https://query.wikidata.org/sparql?query=\(SubtitleProviders.component(query))&format=json",
                                                 headers: ["Accept": "application/sparql-results+json", "User-Agent": "Harbor"]))
        guard let r, r.ok, let rows = r.json?["results"]?["bindings"]?.array else { return nil }
        let all = Set(rows.compactMap { row -> String? in
            let said = ["iso1", "iso3", "langLabel"].lazy.compactMap { row[$0]?["value"]?.string }.first { !$0.isEmpty }
            return said.map(SubLang.normalize).flatMap { SubLang.isKnown($0) ? $0 : nil }
        })
        return all.count == 1 ? all.first! : ""
    }
}
