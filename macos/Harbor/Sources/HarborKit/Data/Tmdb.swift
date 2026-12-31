import Foundation

/// TMDB, with the key the profile keeps sealed in its vault (or the primary's). The same requests
/// as the Mac's tmdb-details.ts (Data.kt `Tmdb`): an IMDb id is found first, then the title with its
/// credits, recommendations and similar titles in one call. Errors never carry the URL out, since
/// it holds the key; a failed request is nil.
public actor Tmdb {
    private static let api = "https://api.themoviedb.org/3"
    private static let img = "https://image.tmdb.org/t/p"

    private let http: HTTPClient
    /// "tt123:movie" to "movie:550", so a title opened again needs one request, not two.
    private var found: [String: String] = [:]
    private var collections: [Int: TmdbCollection] = [:]
    private var people: [Int: Person] = [:]

    public init(http: HTTPClient = URLSessionHTTP()) { self.http = http }

    private func json(_ key: String, _ path: String, _ query: String = "") async -> JSON.Object? {
        try? await ask(key, path, query)
    }

    private func ask(_ key: String, _ path: String, _ query: String = "") async throws -> JSON.Object {
        do { return try await http.getObject("\(Self.api)/\(path)?api_key=\(key)\(query)") } catch { throw BrowseFailure.of(error) }
    }

    /// `tmdb:movie:550` as ("movie", "550"); nil for any other id.
    static func tmdbId(_ id: String) -> (kind: String, id: String)? {
        for kind in ["movie", "tv"] where id.startsWith("tmdb:\(kind):") {
            let n = id.dropFirst("tmdb:\(kind):".count)
            if !n.isEmpty && n.allSatisfy({ $0.isASCII && $0.isNumber }) { return (kind, String(n)) }
        }
        return nil
    }

    /// A show's number at TMDB; nil for an anime counted another way.
    public func showId(_ key: String, _ meta: Meta) async -> String? { await find(key, meta).flatMap { $0.kind == "tv" ? $0.id : nil } }

    /// "movie:550" or "tv:1399" for a title, or nil when TMDB doesn't know it.
    func find(_ key: String, _ meta: Meta) async -> (kind: String, id: String)? { try? await look(key, meta) }

    /// `told`: the number that came with the title is taken for right.
    private func look(_ key: String, _ meta: Meta, told: Bool = true) async throws -> (kind: String, id: String)? {
        if let t = Self.tmdbId(meta.id) { return t }
        let kind = meta.type == "movie" ? "movie" : "tv"
        if meta.id.startsWith("tmdb:") {
            let n = meta.id.dropFirst(5)
            if !n.isEmpty && n.allSatisfy({ $0.isASCII && $0.isNumber }) { return (kind, String(n)) }
        }
        let source = meta.imdbId ?? meta.id
        guard source.startsWith("tt") else { return nil }
        let tt = source.substringBefore(":")
        let cacheKey = "\(tt):\(meta.type)"
        if let hit = found[cacheKey] { let parts = hit.split(on: ":"); return (parts[0], parts[1]) }
        if told, let n = meta.tmdb { return (kind, String(n)) }
        guard let id = try await ask(key, "find/\(tt)", "&external_source=imdb_id")["\(kind)_results"]?.array?.first?.object?["id"]?.text else { return nil }
        found[cacheKey] = "\(kind):\(id)"
        return (kind, id)
    }

    /// `kidsOn` (today's date) keeps the related titles to what a kid profile may be shown.
    public func extras(_ key: String, _ meta: Meta, region: String = "US", kidsOn: String? = nil, options: BrowseOptions = BrowseOptions()) async -> TitleExtras? {
        guard var (kind, id) = await find(key, meta) else { return nil }
        // A series' cast across all its seasons is aggregate_credits; a film's is credits.
        let credits = kind == "tv" ? "aggregate_credits" : "credits"
        let ratings = kind == "tv" ? "content_ratings" : "release_dates"
        var more = ""
        if options.translates { more += ",translations" }
        // Unasked for a language, TMDB lists the artwork in every one.
        if options.art.differs { more += ",images" }
        if kidsOn == nil { more += ",watch/providers" }
        more += ",keywords"
        let wanted = "&append_to_response=\(credits),recommendations,similar,videos,\(ratings)\(more)"
        var page = await json(key, "\(kind)/\(id)", wanted)
        // The number that came with the title may be an old one: TMDB is asked for its own then.
        if page == nil, meta.tmdb != nil, let own = try? await look(key, meta, told: false), own.id != id {
            (kind, id) = own
            page = await json(key, "\(kind)/\(id)", wanted)
        }
        guard let raw = page else { return nil }
        let cast: [CastMember] = (raw[credits]?["cast"]?.array ?? []).compactMap { e in
            guard let c = e.object, let name = c["name"]?.text else { return nil }
            let character = c["character"]?.text
                ?? c["roles"]?.array?.compactMap { $0.object?["character"]?.text?.nilIfBlank }.joined(separator: ", ")
                ?? ""
            return CastMember(name: name, character: character, photo: c["profile_path"]?.text.map { "\(Self.img)/w185\($0)" }, id: c["id"]?.looseInt)
        }
        func metas(_ list: String) -> [Meta] {
            (raw[list]?["results"]?.array ?? [])
                .filter { e in kidsOn.map { day in e.object.map { kidSafeTmdb($0, today: day) } ?? false } ?? true }
                .filter { e in !(options.hideAnime && BrowseTitle(e, kind: kind, options: options)?.isAnime == true) }
                .compactMap { Self.titleMeta($0, kind) }
        }
        // macOS shows one row: the recommendations, then the similar titles not already in it.
        var seen = Set<String>()
        func fresh(_ l: [Meta]) -> [Meta] { l.filter { seen.insert($0.id).inserted }.filter { $0.poster != nil } }
        let first = fresh(metas("recommendations")), related = first + fresh(metas("similar"))
        var out = TitleExtras(cast: cast, related: related, clips: Self.clips(raw["videos"]?.object), rating: Self.rating(raw[ratings]?.object, kind, region))
        out.recommended = first.count
        out.tmdbId = "tmdb:\(kind):\(id)"
        if kidsOn == nil { out.facts = TitleFacts(raw, kind: kind, region: region) }
        out.makeup = TitleMakeup(raw, kind: kind, cast: cast.compactMap(\.id))
        out.name = raw.content(kind == "movie" ? "title" : "name")
        out.overview = raw.content("overview")
        out.tagline = raw.content("tagline")?.trimmed.nilIfBlank
        out.dates = ReleaseDates(raw, kind: kind, region: region)
        out.backdrop = raw.content("backdrop_path").map { "\(Self.img)/w1280\($0)" }
        if options.translates, let theirs = Self.translation(raw["translations"]?["translations"]?.array, options.language) {
            if options.translateTitles, let v = theirs.content("title") ?? theirs.content("name") { out.name = v; out.translatesName = true }
            if options.translateOverviews, let v = theirs.content("overview") { out.overview = v; out.translatesOverview = true }
        }
        if options.art.differs { out.logo = options.art.best(raw["images"]?["logos"]?.array?.filter { $0["file_path"]?.text?.hasSuffix(".svg") != true }, original: raw.content("original_language")).map { "\(Self.img)/w500\($0)" } }
        return out
    }

    /// TMDB's words for a title in a language ("pt-BR"), from that country where there are several.
    static func translation(_ all: [JSON]?, _ language: String) -> JSON.Object? {
        let parts = language.split(separator: "-").map(String.init)
        let same = (all ?? []).compactMap(\.object).filter { $0.content("iso_639_1") == parts.first?.lowercased() }
        let own: JSON.Object? = parts.count > 1 ? same.first { $0.content("iso_3166_1") == parts[1].uppercased() } : nil
        let words = (own.map { [$0] } ?? []) + same
        let data: [JSON.Object] = words.compactMap { $0.object("data") }
        return data.first { $0.content("overview") != nil } ?? data.first { $0.content("title") != nil || $0.content("name") != nil }
    }

    /// A title's YouTube videos, best first, as the Mac ranks them (tmdb-trailers.ts): official
    /// trailers, trailers, official teasers, teasers, then clips and the rest; newest first within each.
    static func clips(_ videos: JSON.Object?) -> [Clip] {
        let order = ["Trailer", "Teaser", "Clip", "Featurette", "Behind the Scenes", "Bloopers"]
        struct V { let clip: Clip; let official: Bool; let published: String }
        let all: [V] = (videos?["results"]?.array ?? []).compactMap { e in
            guard let o = e.object else { return nil }
            func s(_ k: String) -> String? { o[k]?.content }
            guard s("site") == "YouTube", let kind = s("type"), order.contains(kind), let key = s("key") else { return nil }
            return V(clip: Clip(ytId: key, name: s("name") ?? kind, kind: kind), official: o["official"]?.looseBool == true, published: s("published_at") ?? "")
        }
        func rank(_ v: V) -> Int { order.firstIndex(of: v.clip.kind)! * 2 + (v.official ? 0 : 1) }
        let sorted = all.stableSorted { a, b in rank(a) != rank(b) ? rank(a) < rank(b) : a.published > b.published }
        var seen = Set<String>()
        return sorted.map(\.clip).filter { seen.insert($0.ytId).inserted }
    }

    /// The title's age rating in `region`, else in the US: "PG-13", "TV-MA", "UA".
    static func rating(_ raw: JSON.Object?, _ kind: String, _ region: String) -> String? {
        let all = (raw?["results"]?.array ?? []).compactMap(\.object)
        func of(_ country: String) -> String? {
            guard let r = all.first(where: { $0["iso_3166_1"]?.text == country }) else { return nil }
            if kind == "tv" { return r["rating"]?.text?.nilIfBlank }
            // A film's dates by kind of release: the cinema one first (3), then any.
            let dates = (r["release_dates"]?.array ?? []).compactMap(\.object).stableSorted { a, b in
                (a["type"]?.looseInt32 == 3 ? 0 : 1) < (b["type"]?.looseInt32 == 3 ? 0 : 1)
            }
            return dates.lazy.compactMap { $0["certification"]?.text?.trimmed.nilIfBlank }.first
        }
        return of(region) ?? of("US")
    }

    /// A title's videos alone, for a card's trailer where the title's own meta carries none. Throws where TMDB couldn't be asked.
    public func videos(_ key: String, _ meta: Meta) async throws -> [Clip] {
        do {
            guard let (kind, id) = try await look(key, meta) else { return [] }
            return Self.clips(try await ask(key, "\(kind)/\(id)/videos"))
        } catch BrowseFailure.refused(let status) where [401, 404].contains(status) { return [] }
    }

    /// A title from one of TMDB's lists, as a card that opens its page; `kind` is "movie" or "tv".
    static func titleMeta(_ e: JSON, _ kind: String) -> Meta? {
        guard let r = e.object else { return nil }
        func s(_ k: String) -> String? { r[k]?.content }
        guard let rid = s("id"), let name = s("title") ?? s("name") else { return nil }
        let vote = r["vote_average"]?.text.flatMap(Num.double) ?? 0
        return Meta(
            id: "tmdb:\(kind):\(rid)", type: kind == "movie" ? "movie" : "series", name: name,
            poster: s("poster_path").map { "\(img)/w342\($0)" }, background: s("backdrop_path").map { "\(img)/w780\($0)" },
            description: s("overview"), releaseInfo: (s("release_date") ?? s("first_air_date")).map { $0.take(4) },
            imdbRating: vote > 0 ? Num.oneDecimal(vote) : nil
        )
    }

    /// One page of a TMDB list (`trending/movie/week`, `discover/movie`, …), posterless titles left out.
    public func list(_ key: String, path: String, kind: String, query: String = "", keep: @Sendable (JSON.Object) -> Bool = { _ in true }) async -> [Meta]? {
        guard let results = await json(key, path, query)?["results"]?.array else { return nil }
        return results.filter { $0.object.map(keep) ?? false }.compactMap { Self.titleMeta($0, kind) }.filter { $0.poster != nil }
    }

    /// A collection and its films in release order (tmdb-collection.ts); only an answer is kept.
    public func collection(_ key: String, id: Int) async -> TmdbCollection? {
        if let kept = collections[id] { return kept }
        guard let raw = await json(key, "collection/\(id)") else { return nil }
        func s(_ k: String) -> String? { raw[k]?.content }
        let parts = (raw["parts"]?.array ?? []).compactMap { e -> (Meta, String)? in
            Self.titleMeta(e, "movie").map { ($0, e.object?["release_date"]?.content ?? "zzz") }
        }.stableSorted { $0.1 < $1.1 }.map(\.0)
        let c = TmdbCollection(
            id: id, name: s("name") ?? "", overview: s("overview"),
            poster: s("poster_path").map { "\(Self.img)/w342\($0)" }, backdrop: s("backdrop_path").map { "\(Self.img)/w1280\($0)" }, parts: parts)
        collections[id] = c
        return c
    }

    /// A person and their work, as the Mac's person page (tmdb-people.ts, person-utils.ts):
    /// Known For first, then films, shows and the crew work. Cameos, archive footage and playing
    /// themselves are left out of the acting rows; each title shows once a row.
    public func person(_ key: String, id: Int) async -> Person? {
        if let kept = people[id] { return kept }
        guard let raw = await json(key, "person/\(id)", "&append_to_response=combined_credits") else { return nil }
        func s(_ o: JSON.Object, _ k: String) -> String? { o[k]?.content }
        func d(_ o: JSON.Object, _ k: String) -> Double { o[k]?.text.flatMap(Num.double) ?? 0 }
        struct Credit {
            let o: JSON.Object, meta: Meta, tv: Bool
            let votes: Double, popularity: Double, order: Int, episodes: Int, character: String, job: String
        }
        func credits(_ list: String) -> [Credit] {
            (raw["combined_credits"]?[list]?.array ?? []).compactMap { e in
                guard let o = e.object, let kind = s(o, "media_type"), kind == "movie" || kind == "tv",
                      let rid = s(o, "id"), let poster = s(o, "poster_path"), let name = s(o, "title") ?? s(o, "name") else { return nil }
                let vote = d(o, "vote_average")
                let meta = Meta(
                    id: "tmdb:\(kind):\(rid)", type: kind == "movie" ? "movie" : "series", name: name,
                    poster: "\(Self.img)/w342\(poster)", background: s(o, "backdrop_path").map { "\(Self.img)/w780\($0)" },
                    description: s(o, "overview"), releaseInfo: (s(o, "release_date") ?? s(o, "first_air_date")).map { $0.take(4) },
                    imdbRating: vote > 0 ? Num.oneDecimal(vote) : nil)
                return Credit(
                    o: o, meta: meta, tv: kind == "tv", votes: d(o, "vote_count"), popularity: d(o, "popularity"),
                    order: o["order"]?.looseInt32 ?? 99, episodes: o["episode_count"]?.looseInt32 ?? 0,
                    character: s(o, "character") ?? "", job: s(o, "job") ?? "")
            }
        }
        let cast = credits("cast").filter { !Self.cameo($0.character, tv: $0.tv, episodes: $0.episodes) }
        let crew = credits("crew")
        func notable(_ c: Credit) -> Double {
            if !c.tv { return c.votes * (c.order < 5 ? 1.25 : 1.0) }
            if c.episodes < 3 { return c.votes * 0.25 }
            return c.votes * min(4.5, 1 + log2(Double(c.episodes) / 2.0)) * (c.order < 5 ? 1.4 : 1.0)
        }
        func distinct(_ list: [Credit]) -> [Meta] {
            var seen = Set<String>()
            return list.filter { seen.insert($0.meta.id).inserted }.map(\.meta)
        }
        func titles(_ list: [Credit]) -> [Meta] { distinct(list.stableSorted { $0.popularity > $1.popularity }) }
        let department = s(raw, "known_for_department")
        let acting = department == nil || department == "Acting"
        let pool = acting ? cast : crew.filter { s($0.o, "department") == department }
        let known = Array(distinct(pool.stableSorted { notable($0) > notable($1) }).prefix(12))
        func jobs(_ names: String...) -> [Meta] { titles(crew.filter { names.contains($0.job) }) }
        let rows = [
            Row("Known for", known),
            Row("Films", titles(cast.filter { !$0.tv })),
            Row("Shows", titles(cast.filter(\.tv))),
            Row("Directing", jobs("Director")),
            Row("Writing", jobs("Writer", "Screenplay", "Story", "Teleplay", "Author", "Novel", "Original Story")),
            Row("Producing", jobs("Producer", "Executive Producer")),
        ].filter { !$0.items.isEmpty }
        guard let name = s(raw, "name") else { return nil }
        let p = Person(
            name: name, photo: s(raw, "profile_path").map { "\(Self.img)/h632\($0)" }, department: department,
            born: s(raw, "birthday"), died: s(raw, "deathday"), place: s(raw, "place_of_birth"), bio: s(raw, "biography"), rows: rows)
        people[id] = p
        return p
    }

    /// The Mac's isCameoOrGuest: uncredited, archive footage, or playing themselves (unless a long-running show).
    static func cameo(_ character: String, tv: Bool, episodes: Int) -> Bool {
        let c = character.lowercased()
        if c.contains("(uncredited)") || c.contains("archive footage") || c.contains("archival footage") { return true }
        let t = c.trimmed
        let isSelf = ["self", "himself", "herself", "themselves"].contains { w in
            guard t.hasPrefix(w) else { return false }
            // `\b` after the word: the end, or anything that isn't a letter, digit or underscore.
            guard let next = t.dropFirst(w.count).unicodeScalars.first else { return true }
            return !(next.properties.isAlphabetic || next.properties.numericType != nil || next == "_")
        }
        return isSelf && !(tv && episodes >= 8)
    }

    /// The IMDb id of a `tmdb:movie:N` / `tmdb:tv:N` title, so Cinemeta can serve its page.
    public func imdbId(_ key: String, id: String) async -> String? {
        guard let (kind, n) = Self.tmdbId(id) else { return nil }
        return await json(key, "\(kind)/\(n)/external_ids")?["imdb_id"]?.text.flatMap { $0.startsWith("tt") ? $0 : nil }
    }
}

extension Array {
    /// Kotlin's sortedBy: equal elements keep their order.
    func stableSorted(by less: (Element, Element) -> Bool) -> [Element] {
        enumerated().sorted { a, b in less(a.element, b.element) || (!less(b.element, a.element) && a.offset < b.offset) }.map(\.element)
    }
}
