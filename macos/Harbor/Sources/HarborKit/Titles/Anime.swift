import Foundation

/// Anime, as the Mac's Anime page has it (jikan.ts, anime-rows.tsx): MyAnimeList's lists from a
/// Jikan mirror, each title a `mal:N` card. Opened, the card becomes its Kitsu entry (ARM maps
/// the ids), whose page and episodes anime-kitsu serves and whose streams the addons find.
///
/// What is here is what is made of the answers and the addresses to ask; asking is the caller's.
public enum Anime {
    public static let base = "https://api.tenrai.org/v1"
    public static let fallback = "https://jikanfortheweebs.midnightignite.me/v4"
    public static let kitsuMeta = "https://anime-kitsu.strem.fun"

    /// The Mac's rows, in its order.
    public static let rows: [(title: String, path: String)] = [
        ("Airing now", "/seasons/now"),
        ("Top airing on MAL", "/top/anime?filter=airing"),
        ("Upcoming season", "/seasons/upcoming"),
        ("Top series on MAL", "/top/anime?type=tv"),
        ("Top movies on MAL", "/top/anime?type=movie"),
        ("Most popular on MAL", "/top/anime?filter=bypopularity"),
        ("Top rated on MAL", "/top/anime"),
    ]

    private static let seriesTypes: Set<String> = ["TV", "OVA", "ONA", "Special"]

    /// One list, 25 titles, adult ones left out: the address on the first source, or on the mirror
    /// that stands in when the first fails.
    public static func rowURL(_ path: String, mirror: Bool = false) -> String {
        let query = (path.contains("?") ? "&" : "?") + "limit=25&sfw=true"
        return (mirror ? fallback : base) + path + query
    }

    public static func parse(_ page: JSON.Object, naming: AnimeNaming = .english) -> [Meta] {
        let items = (page["data"]?.array ?? []).compactMap(\.object).filter { !adult($0) }
        // A franchise shows once, as its first entry (the Mac's franchise anchor): "Season 2"
        // and "Part 2" fold into the show they continue.
        var groups: [String: [JSON.Object]] = [:]
        for a in items { groups[franchiseKey(title(a)), default: []].append(a) }
        var seen = Set<String>()
        var out: [Meta] = []
        for a in items {
            let key = franchiseKey(title(a))
            if !seen.insert(key).inserted { continue }
            var anchor = groups[key]![0]
            for candidate in groups[key]!.dropFirst() where (age(candidate), num(candidate, "mal_id") ?? 0) < (age(anchor), num(anchor, "mal_id") ?? 0) {
                anchor = candidate
            }
            if let m = meta(anchor, naming) { out.append(m) }
        }
        var names = Set<String>()
        return out.filter { names.insert($0.name.trimmed.lowercased()).inserted }
    }

    private static func meta(_ a: JSON.Object, _ naming: AnimeNaming) -> Meta? {
        guard let id = num(a, "mal_id") else { return nil }
        let images = a["images"]?.object
        func img(_ kind: String, _ k: String) -> String? { images?[kind]?.object.flatMap { str($0, k) } }
        let poster = img("webp", "large_image_url") ?? img("jpg", "large_image_url") ?? img("webp", "image_url") ?? img("jpg", "image_url")
        let type = str(a, "type")
        let score = a["score"]?.looseDouble
        return Meta(
            id: "mal:\(id)",
            type: type == nil || seriesTypes.contains(type!) ? "series" : "movie",
            name: naming.pick(english: str(a, "title_english"), romaji: str(a, "title"), native: str(a, "title_japanese")) ?? "Unknown",
            poster: poster,
            description: str(a, "synopsis"),
            releaseInfo: a["year"]?.looseInt32.map(String.init) ?? a["aired"]?.object.flatMap { str($0, "from") }?.take(4),
            imdbRating: score.map(Num.oneDecimal),
            genres: (a["genres"]?.array ?? []).compactMap { $0.object.flatMap { str($0, "name") } }
        )
    }

    private static func title(_ a: JSON.Object) -> String {
        str(a, "title_english") ?? str(a, "title") ?? str(a, "title_japanese") ?? "Unknown"
    }

    private static func age(_ a: JSON.Object) -> Int {
        a["year"]?.looseInt32 ?? a["aired"]?.object.flatMap { str($0, "from") }?.take(4).toInt ?? 9999
    }

    private static func adult(_ a: JSON.Object) -> Bool {
        if str(a, "rating")?.startsWith("Rx") == true { return true }
        return (a["genres"]?.array ?? []).contains { g in
            guard let name = g.object.flatMap({ str($0, "name") }) else { return false }
            return name == "Hentai" || name == "Erotica"
        }
    }

    // `\s` and `\d` are the ASCII ones, as in the TV's regexes.
    private static let s = "[ \\t\\n\\x0B\\f\\r]"
    private static let strip: [NSRegularExpression] = [
        "\(s)*[-:(]?\(s)*(?:1st|2nd|3rd|4th|5th|6th|7th|8th|9th|10th|11th|12th|First|Second|Third|Fourth|Fifth|Sixth|Seventh|Eighth|Ninth|Tenth|Final|Last)\(s)+(?:Season|Cour|Part|Chapter)\\b.*$",
        "\(s)*[-:(]?\(s)*Season\(s)+[0-9]+\\b.*$",
        "\(s)*[-:(]?\(s)*S[0-9]+(?:\(s)|\\)|:|$).*",
        "\(s)*[-:(]?\(s)*(?:Part|Cour|Chapter)\(s)+[0-9]+\\b.*$",
        "\(s)*[-:(]?\(s)*(?:II|III|IV|V|VI|VII|VIII|IX|X)\\b[) \\t\\n\\x0B\\f\\r:-]*$",
    ].map { try! NSRegularExpression(pattern: $0, options: .caseInsensitive) } + [
        try! NSRegularExpression(pattern: "\(s)+[-:(]*\(s)*(?:19|20)[0-9]{2}[) \\t\\n\\x0B\\f\\r:]*$"),
    ]
    private static let tail = try! NSRegularExpression(pattern: "[ \\t\\n\\x0B\\f\\r°'.\"’˚_:-]+$")

    private static func removing(_ re: NSRegularExpression, from t: String) -> String {
        re.stringByReplacingMatches(in: t, range: NSRange(location: 0, length: t.utf16.count), withTemplate: "")
    }

    public static func franchiseKey(_ name: String) -> String { franchiseName(name).lowercased() }

    /// A title without the season or part it is of: "Bleach" for "Bleach Season 2".
    public static func franchiseName(_ name: String) -> String {
        var t = name
        for re in strip { t = removing(re, from: t) }
        return removing(tail, from: t).trimmed
    }

    /// The Kitsu entry in ARM's answer for a MyAnimeList id; nil when it has none.
    public static func kitsuOf(_ arm: JSON.Object) -> Int? { num(arm, "kitsu") }

    /// An entry's numbers on the other listings, from ARM; nil where it knows none. Posted because its cache has
    /// served one show's answer to every GET, and an answer about another show is refused: it would put progress
    /// on the wrong entry.
    static func arm(_ source: String, _ id: Int, _ http: HTTPClient) async throws -> JSON.Object? {
        let r = try await http.send(.json("POST", "https://relations.yuna.moe/api/ids", .object([source: JSON(id)])))
        guard r.ok else { throw HTTPStatus(status: r.status) }
        guard let o = r.json?.object else { return nil }
        guard num(o, source) == id else { throw HTTPStatus(status: 200) }
        return o
    }

    /// The MyAnimeList id in ARM's answer for a Kitsu entry.
    public static func malOfKitsu(_ arm: JSON.Object) -> Int? { num(arm, "myanimelist") }

    /// One IMDb id covers every season, special and film of a show. A film's page takes the film;
    /// a show's takes its first season's entry.
    public static func pickMal(_ entries: [JSON], series: Bool) -> Int? {
        let known = entries.compactMap(\.object).filter { num($0, "myanimelist") != nil }
        let kinds: Set<String> = series ? ["TV", "ONA"] : ["MOVIE"]
        func order(_ o: JSON.Object) -> (Int, Int) {
            (num(o, "themoviedb-season").flatMap { $0 > 0 ? $0 : nil } ?? Int.max, num(o, "myanimelist")!)
        }
        var best: JSON.Object?
        for o in known where str(o, "media").map(kinds.contains) == true {
            if best == nil || order(o) < order(best!) { best = o }
        }
        return (best ?? known.first).flatMap { num($0, "myanimelist") }
    }

    /// MyAnimeList's score in a title's answer, from the same mirrors as its lists.
    public static func score(_ body: JSON.Object) -> String? {
        guard let got = body["data"]?.object?["score"]?.looseDouble, got > 0 else { return nil }
        return Num.oneDecimal(got)
    }

    private static func str(_ o: JSON.Object, _ k: String) -> String? { o[k]?.content }
    private static func num(_ o: JSON.Object, _ k: String) -> Int? { o[k]?.looseInt }
}
