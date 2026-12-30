import Foundation

/// The prize of each title on a card, from the app's own files. A page asks about hundreds of
/// titles, so only who won is kept, by name; the file itself is let go once that is made.
public actor CardAwards {
    private struct Entry: Decodable { var year: Int; var title: String?; var won: Bool? }
    private struct Bucket: Decodable { var entries: [Entry] }
    private struct Win { var type: String; var year: Int }

    private let lists: BundledLists
    private let anime: Awards
    private var wins: [String: [Win]]?

    public init(_ lists: BundledLists) { self.lists = lists; anime = Awards(lists) }

    private func index() -> [String: [Win]] {
        if let wins { return wins }
        var out: [String: [Win]] = [:]
        for (type, buckets) in lists.files.decode([String: [String: Bucket]].self, "awards.json") ?? [:] {
            for b in buckets.values {
                for e in b.entries where e.won != false {
                    let name = Awards.plain(e.title ?? "")
                    if !name.isEmpty { out[name, default: []].append(Win(type: type, year: e.year)) }
                }
            }
        }
        wins = out
        return out
    }

    /// By name, within a year of when it came out.
    public func of(_ name: String, year: Int?, isAnime: Bool) async -> CardAward? {
        if isAnime { return CardAward.best(anime: await anime.ofAnime([name], year: year)) }
        let won = (index()[Awards.plain(name)] ?? []).filter { w in year.map { abs(w.year - $0) <= 1 } ?? true }
        guard !won.isEmpty else { return nil }
        return CardAward.best(Dictionary(grouping: won, by: \.type).mapValues { $0.map { .init(category: nil, year: $0.year, won: true, people: []) } })
    }
}

extension Browsing {
    /// The score IMDb gives a title: OMDb's where there is a key, else Cinemeta's. A page of cards asks for a
    /// great many: Harbor's own service, which signs people in too, is left for when that fails.
    public func imdbScore(_ imdb: String, movie: Bool, omdbKey: String?) async -> [CardScore] {
        if let k = omdbKey?.trimmed.nilIfBlank, let r = await Ratings.fetch(http, imdb: imdb, movie: movie, omdbKey: k, mdblistKey: nil, list: true) {
            let found = [r.imdb.flatMap(Double.init).map { CardScore(.imdb, $0) }, r.rtCritics.map { CardScore(.rt, Double($0)) }].compactMap { $0 }
            if !found.isEmpty { return found }
        }
        guard let o = try? await http.title(movie ? "movie" : "series", imdb, first: .cinemeta),
              let v = o.object?.content("imdbRating").flatMap(Double.init), v > 0 else { return [] }
        return [CardScore(.imdb, v)]
    }

    /// Whether an anime has a dub, by the list of them.
    public func dubbed(_ id: String, in list: DubList) async -> Bool {
        let n = Int(id.drop { $0 != ":" }.dropFirst().prefix { $0.isNumber })
        if id.hasPrefix("mal:") { return list.has(mal: n, aniList: nil) }
        if id.hasPrefix("anilist:") { return list.has(mal: nil, aniList: n) }
        guard id.hasPrefix("kitsu:"), let ids = await animeIds(Meta(id: id, type: "series"), nil) else { return false }
        return list.has(mal: ids.mal, aniList: ids.aniList)
    }

    public func dubs() async -> DubList? {
        guard let r = try? await http.send(HTTPRequest("GET", DubList.address)), r.ok else { return nil }
        return DubList(r.json)
    }
}
