import Foundation

/// What AniList and Kitsu add to an anime's page (anilist/media-details.ts, anime-characters.ts, kitsu.ts).
public struct AnimeDetails: Hashable, Sendable {
    public struct Airing: Hashable, Sendable { public var episode: Int; public var at: Int }
    public struct Character: Hashable, Sendable, Identifiable { public var id: String; public var name: String; public var photo: String?; public var role: String?; public var favourites: Int? }
    public struct Share: Hashable, Sendable, Identifiable { public var label: String; public var count: Int; public var id: String { label } }
    public struct Related: Hashable, Sendable, Identifiable {
        public var meta: Meta
        /// "Sequel", then what kind of thing it is: "Movie".
        public var relation: String, format: String?
        /// Announced, and not out yet.
        public var upcoming = false
        public var id: String { meta.id }
    }

    public var native: String?, romaji: String?, english: String?
    public var synonyms: [String] = []
    public var next: Airing?
    public var characters: [Character] = []
    /// How many are watching it, have seen it, gave up on it: most first.
    public var watching: [Share] = []
    public var related: [Related] = []
    /// Where it streams, by Kitsu.
    public var services: [TitleFacts.Service] = []

    public init() {}

    /// The names it goes by, other than the one the page has (anime-titles-block.tsx).
    public func names(besides title: String) -> [(label: String, text: String)] {
        var seen: Set<String> = [title.trimmed.lowercased()]
        var out: [(String, String)] = [(trKey("Native Title"), native), (trKey("Romaji"), romaji), (trKey("English"), english)].compactMap { label, t in
            guard let t = t?.trimmed.nilIfBlank, seen.insert(t.lowercased()).inserted else { return nil }
            return (label, t)
        }
        let more = synonyms.filter { !seen.contains($0.lowercased()) }.prefix(4)
        if !more.isEmpty { out.append((trKey("Also Known As"), more.joined(separator: "\u{00A0}\u{00A0}•  "))) }
        return out
    }

    static let query = """
        query ($id: Int) { Media(id: $id) {
          title { native romaji english } synonyms
          nextAiringEpisode { airingAt episode }
          stats { statusDistribution { status amount } }
          relations { edges { relationType(version: 2) node { type status startDate { year } \(AniListBrowse.fields) } } }
          characters(sort: [ROLE, FAVOURITES_DESC], perPage: 25, page: 1) { edges { role node { id favourites name { full } image { large medium } } } }
        } }
        """

    init(aniList media: JSON.Object, naming: AnimeNaming) {
        let t = media.object("title")
        (native, romaji, english) = (t?.content("native"), t?.content("romaji"), t?.content("english"))
        synonyms = (media.array("synonyms") ?? []).compactMap { $0.text?.trimmed.nilIfBlank }
        if let n = media.object("nextAiringEpisode"), let at = n.int("airingAt"), let e = n.int("episode") { next = Airing(episode: e, at: at * 1000) }
        watching = (media.object("stats")?.array("statusDistribution") ?? []).compactMap { s in
            guard let o = s.object, let n = o.int("amount"), n > 0, let k = o.content("status") else { return nil }
            return Share(label: Self.states[k] ?? k, count: n)
        }.stableSorted { $0.count > $1.count }
        related = (media.object("relations")?.array("edges") ?? []).compactMap { e in
            guard let node = e["node"], let o = node.object, o.content("type") != "MANGA", var m = AniListBrowse.Media(node, naming)?.meta else { return nil }
            m.releaseInfo = m.releaseInfo ?? o.object("startDate")?.int("year").map(String.init)
            return Related(meta: m, relation: e["relationType"]?.text.flatMap { Self.relations[$0] } ?? "Related", format: o.content("format").map { Self.formats[$0] ?? $0 }, upcoming: o.content("status") == "NOT_YET_RELEASED")
        }
        characters = (media.object("characters")?.array("edges") ?? []).compactMap { e in
            guard let o = e["node"]?.object, let id = o.int("id"), let name = o.object("name")?.content("full")?.trimmed.nilIfBlank else { return nil }
            return Character(id: String(id), name: name, photo: o.object("image")?.content("large") ?? o.object("image")?.content("medium"), role: e["role"]?.text.flatMap { Self.roles[$0] }, favourites: o.int("favourites").flatMap { $0 > 0 ? $0 : nil })
        }
    }

    /// character-card.tsx formatCount: 842, "4.2K", "128K".
    public static func count(_ n: Int) -> String {
        guard n >= 1000 else { return "\(n)" }
        let k = Double(n) / 1000
        return k >= 100 || k == k.rounded() ? "\(Int((k + 0.5).rounded(.down)))K" : "\(Num.oneDecimal(k))K"
    }

    static let roles = ["MAIN": trKey("Main"), "SUPPORTING": trKey("Supporting"), "BACKGROUND": trKey("Background")]
    static let states = ["CURRENT": trKey("Watching"), "PLANNING": trKey("Plan to Watch"), "COMPLETED": trKey("Completed"), "DROPPED": trKey("Dropped"), "PAUSED": trKey("On Hold"), "REPEATING": trKey("Rewatching")]
    static let formats = ["TV": trKey("TV"), "TV_SHORT": trKey("TV Short"), "MOVIE": trKey("Movie"), "SPECIAL": trKey("Special"), "OVA": trKey("OVA"), "ONA": trKey("ONA"), "MUSIC": trKey("Music")]
    static let relations = [
        "ADAPTATION": trKey("Adaptation"), "PREQUEL": trKey("Prequel"), "SEQUEL": trKey("Sequel"), "PARENT": trKey("Parent Story"), "SIDE_STORY": trKey("Side Story"), "CHARACTER": trKey("Character"), "SUMMARY": trKey("Summary"),
        "ALTERNATIVE": trKey("Alternative"), "SPIN_OFF": trKey("Spin-off"), "SOURCE": trKey("Source"), "COMPILATION": trKey("Compilation"), "CONTAINS": trKey("Contains"), "OTHER": trKey("Other"),
    ]

    /// Kitsu's links to services, each once.
    static func services(_ answer: JSON.Object) -> [TitleFacts.Service] {
        let names = Dictionary((answer.array("included") ?? []).compactMap { i in i["type"]?.text == "streamers" ? i["id"]?.text.flatMap { id in i["attributes"]?["siteName"]?.text.map { (id, $0) } } : nil }) { a, _ in a }
        var seen = Set<String>()
        return (answer.array("data") ?? []).compactMap { l in
            guard let id = l["relationships"]?["streamer"]?["data"]?["id"]?.text, let number = Int(id), let url = l["attributes"]?["url"]?.text,
                  url.hasPrefix("http"), let name = names[id], seen.insert(name.lowercased()).inserted else { return nil }
            return .init(id: -number, name: name, logo: nil, link: url, mark: mark(name))
        }
    }

    private static let marks = [
        ("crunchyroll", "crunchyroll.svg"), ("netflix", "netflix.svg"), ("hulu", "hulu.svg"), ("hidive", "hidive.png"), ("amazon", "prime.svg"), ("prime", "prime.svg"), ("disney", "disney.svg"),
        ("youtube", "youtube.png"), ("apple", "apple.svg"), ("max", "max.svg"),
    ]
    /// A file in "Lists/services".
    static func mark(_ service: String) -> String? { let s = service.lowercased(); return marks.first { s.contains($0.0) }?.1 }
}

extension Browsing {
    /// An anime's entry on Kitsu, on AniList and on MyAnimeList. A title that goes by its IMDb or TMDB id is one
    /// where TMDB says it is Japanese animation.
    func animeIds(_ m: Meta, _ facts: TitleFacts?) async -> (kitsu: Int?, aniList: Int?, mal: Int?)? {
        func number(_ prefix: String) -> Int? { m.id.hasPrefix(prefix) ? Int(m.id.dropFirst(prefix.count).prefix { $0.isNumber }) : nil }
        func ask(_ url: String) async -> JSON.Object? { try? await http.getObject(url) }
        for (prefix, source) in [("kitsu:", "kitsu"), ("mal:", "myanimelist"), ("anilist:", "anilist")] {
            guard let n = number(prefix) else { continue }
            let known = await ask("https://relations.yuna.moe/api/ids?source=\(source)&id=\(n)")
            var ids = (kitsu: source == "kitsu" ? n : known.flatMap(Anime.kitsuOf), aniList: source == "anilist" ? n : known?.int("anilist"), mal: source == "myanimelist" ? n : known?.int("myanimelist"))
            if ids.kitsu == nil || ids.aniList == nil || ids.mal == nil, let more = await ask("https://api.ani.zip/mappings?\(source == "myanimelist" ? "mal" : source)_id=\(n)")?.object("mappings") {
                ids = (ids.kitsu ?? more.int("kitsu_id"), ids.aniList ?? more.int("anilist_id"), ids.mal ?? more.int("mal_id"))
            }
            return ids
        }
        guard facts?.isAnime == true else { return nil }
        let by = (m.imdbId ?? m.id).hasPrefix("tt") ? "imdb_id=\((m.imdbId ?? m.id).substringBefore(":"))" : Tmdb.tmdbId(m.id).map { "themoviedb_id=\($0.id)" }
        guard let by, let ids = await ask("https://api.ani.zip/mappings?\(by)")?.object("mappings") else { return nil }
        return (ids.int("kitsu_id"), ids.int("anilist_id"), ids.int("mal_id"))
    }

    /// Nil for what isn't anime, and for a kid.
    public func animeDetails(of m: Meta, facts: TitleFacts?) async -> AnimeDetails? {
        guard !viewer.isKid, let ids = await animeIds(m, facts) else { return nil }
        async let links = ids.kitsu.asyncMap { [http] n in
            try? await http.getObject("https://kitsu.io/api/edge/anime/\(n)/streaming-links?include=streamer&page%5Blimit%5D=20")
        }
        var out = AnimeDetails()
        if let n = ids.aniList, let media = try? await aniList.ask(AnimeDetails.query, ["id": JSON(n)])["Media"]?.object {
            out = AnimeDetails(aniList: media, naming: options.animeNaming)
        }
        if let l = await links ?? nil { out.services = AnimeDetails.services(l) }
        return out
    }
}
